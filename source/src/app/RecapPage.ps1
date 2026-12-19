# Session recap, the app side (service: src\core\Recap.ps1, card: src\ui\RecapCard.cs): the look at the running games on
# the 2 s tick, the card when a game closes, and the module's page. The module's On / Off pill is in the page header.

$script:RecapUi = $null
$script:RecapWin = $null        # the card window, made on the first card
$script:RecapShownInfo = $null  # what the last card showed (tests)
$script:RecapHold = 600         # s: a card that could not be shown (another game running) is dropped after this long

function Set-RecapOn([bool]$On) {
    $c = Get-RecapConfig
    $c.on = $On
    Save-Store
    if (-not $On) { Stop-RecapWatch; Close-RecapCard }
}
function Close-RecapCard { $w = $script:RecapWin; if ($w -and -not $w.IsDisposed -and $w.Visible) { $w.Dismiss() } }

# What the card shows for one session: only numbers that exist, at most four tiles.
function New-RecapInfo($Session, [int]$Today) {
    $i = New-Object RecapInfo
    $i.Kicker = Tx 'Session over'
    $i.Game = [string]$Session.Name
    $i.Seconds = [int]$Session.Sec
    $i.Caption = Tx 'played this session'
    $values = New-Object Collections.Generic.List[string]; $labels = New-Object Collections.Generic.List[string]
    if ($Today -gt 0) { $values.Add((Format-RecapDuration $Today)); $labels.Add((Tx 'today')) }
    if ($Session.Fps -gt 0) { $values.Add([string]$Session.Fps); $labels.Add((Tx 'average FPS')) }
    if ($Session.Clips -gt 0) { $values.Add([string]$Session.Clips); $labels.Add((Txn $Session.Clips 'clip' 'clips')) }
    if ($Session.Shots -gt 0) { $values.Add([string]$Session.Shots); $labels.Add((Txn $Session.Shots 'screenshot' 'screenshots')) }
    if ($Session.Videos -gt 0) { $values.Add([string]$Session.Videos); $labels.Add((Txn $Session.Videos 'video' 'videos')) }
    $n = [Math]::Min(4, $values.Count)
    $i.TileValues = [string[]]@($values | Select-Object -First $n)
    $i.TileLabels = [string[]]@($labels | Select-Object -First $n)
    return $i
}

function Show-RecapCard($Info) {
    $script:RecapShownInfo = $Info
    if ($script:Headless) { return }   # -Shots / tests: nothing on the real screen
    if (-not $script:RecapWin -or $script:RecapWin.IsDisposed) { $script:RecapWin = New-Object RecapCard }
    $script:RecapWin.ShowCard($Info, (Get-RecapConfig).cardSeconds, [Windows.Forms.Screen]::PrimaryScreen.WorkingArea)
}

# Called every 2 s with the running process names (Invoke-TickPhase). Nothing happens while the module is off.
function Invoke-RecapTick($Names, [datetime]$Now = (Get-Date)) {
    if (-not (Get-RecapConfig).on) { return }
    $running = @(Get-RecapRunning $Names)
    $done = @(Step-Recap $running $Now)
    if ($done.Count) {
        $script:Recap.Pending = @($done | Sort-Object Sec -Descending)[0]; $script:Recap.PendingAt = $Now
        if ($script:CurrentPage -eq 'Recap') { Sync-RecapPage }
    }
    # never over a game: a card waits for the last one to close, and a game that starts takes the card away
    if ($running.Count) { Close-RecapCard; if ($script:Recap.Pending -and ($Now - $script:Recap.PendingAt).TotalSeconds -gt $script:RecapHold) { $script:Recap.Pending = $null }; return }
    $p = $script:Recap.Pending
    if (-not $p) { return }
    if ((Get-Command Test-SafetyBlocked -ErrorAction SilentlyContinue) -and (Test-SafetyBlocked 'otherOverlays')) { return }
    $script:Recap.Pending = $null
    if (($Now - $script:Recap.PendingAt).TotalSeconds -gt $script:RecapHold) { return }
    Show-RecapCard (New-RecapInfo $p (Get-RecapToday $p.Id $Now))
}

# 'Show the card': the last real session, else an example that says so.
function Show-RecapPreview {
    $last = @((Get-RecapData).Sessions | Select-Object -Last 1)
    if ($last.Count) { $i = New-RecapInfo $last[0] (Get-RecapToday $last[0].Id); $i.Kicker = Tx 'Your last session' }
    else {
        $i = New-RecapInfo ([pscustomobject]@{ Name = (Tx 'Your game'); Sec = 5040; Fps = 0; Clips = 0; Shots = 0; Videos = 0 }) 7500
        $i.Kicker = Tx 'Example'
    }
    Show-RecapCard $i
}

# ---------- Page ----------
function Get-RecapHistoryExtra($S) {
    $p = @()
    if ($S.Fps -gt 0) { $p += (Tx '{0} FPS' $S.Fps) }
    if ($S.Clips -gt 0) { $p += (Txn $S.Clips '{0} clip' '{0} clips') }
    if ($S.Shots -gt 0) { $p += (Txn $S.Shots '{0} screenshot' '{0} screenshots') }
    if ($S.Videos -gt 0) { $p += (Txn $S.Videos '{0} video' '{0} videos') }
    return ($p -join ', ')
}

function Build-RecapPage($pg) {
    [DarkScroll]::Apply($pg); $pg.AutoScroll = $true
    $sub = Add-PageHeader $pg (Tx 'Session recap') (Tx 'When a game closes, a card shows how long you played.')
    $script:RecapUi = @{ Page = $pg; Sub = $sub; History = $null }
    $card = Add-Card $pg '' 40 92 760 150
    [void](Add-Caption $card (Tx 'The card') 22 14 200)
    $l = Add-Text $card (Tx 'Stays on screen') 22 40 150 36 9.5 'Text'; $l.TextAlign = 'MiddleLeft'
    $c = Add-Combo $card @((Tx '6 seconds'), (Tx '10 seconds'), (Tx '15 seconds'), (Tx '30 seconds'), (Tx 'Until I click it')) 176 40 180
    $script:RecapUi.Stay = $c
    $c.Add_SelectionChangeCommitted({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { (Get-RecapConfig).cardSeconds = $script:RecapCardChoices[$this.SelectedIndex]; Save-Store } })
    $l2 = Add-Text $card (Tx 'Shortest session') 390 40 160 36 9.5 'Text'; $l2.TextAlign = 'MiddleLeft'
    $m = Add-Combo $card @((Tx '1 minute'), (Tx '3 minutes'), (Tx '5 minutes'), (Tx '10 minutes'), (Tx '20 minutes')) 558 40 180
    $script:RecapUi.Min = $m
    $m.Add_SelectionChangeCommitted({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { (Get-RecapConfig).minMinutes = $script:RecapMinChoices[$this.SelectedIndex]; Save-Store } })
    $b = Add-Btn $card (Tx 'Show the card') 22 96 170 30
    $script:RecapUi.Preview = $b
    $b.Add_Click({ Show-RecapPreview })
    $n = Add-Text $card (Tx 'Shorter sessions get no card. Time is counted only while FastConfig runs.') 210 94 528 36 8.5 'Muted'
    $n.TextAlign = 'MiddleLeft'
    Sync-RecapPage
}

# The settings and the history, from what is stored now.
function Sync-RecapPage {
    $u = $script:RecapUi; if (-not $u) { return }
    $cfg = Get-RecapConfig
    $was = $script:Loading; $script:Loading = $true
    try {
        $u.Stay.SelectedIndex = [Array]::IndexOf([int[]]$script:RecapCardChoices, [int]$cfg.cardSeconds)
        $u.Min.SelectedIndex = [Array]::IndexOf([int[]]$script:RecapMinChoices, [int]$cfg.minMinutes)
    } finally { $script:Loading = $was }
    $sessions = @((Get-RecapData).Sessions); [Array]::Reverse($sessions)
    $pg = $u.Page
    $scroll = $pg.AutoScrollPosition
    $pg.AutoScrollPosition = New-Object Drawing.Point(0, 0)
    if ($u.History) { $pg.Controls.Remove($u.History); $u.History.Dispose(); $u.History = $null }
    $rows = [Math]::Max(1, $sessions.Count)
    $card = Add-Card $pg '' 40 254 760 (88 + 26 * $rows)
    $u.History = $card
    [void](Add-Caption $card (Tx 'History') 22 14 200)
    if (-not $sessions.Count) { [void](Add-Text $card (Tx 'No session yet. Switch the recap on, then play.') 22 42 716 20 9 'Muted') }
    $y = 42
    foreach ($s in $sessions) {
        [void](Add-Text $card (Format-UiDate $s.End.ToLocalTime() 'd MMM, HH:mm') 22 $y 130 20 9 'Muted')   # i18n-ok
        $g = Add-Text $card $s.Name 156 $y 240 20 9.5 'Text'; $g.AutoEllipsis = $true
        [void](Add-Text $card (Format-RecapDuration $s.Sec) 402 $y 100 20 9.5 'Text' -Bold)
        $e = Add-Text $card (Get-RecapHistoryExtra $s) 508 $y 230 20 9 'Muted'; $e.AutoEllipsis = $true
        $y += 26
    }
    $clear = Add-Btn $card (Tx 'Clear history') 22 (48 + 26 * $rows) 150 30 -Flat
    $u.Clear = $clear
    $clear.Enabled = [bool]$sessions.Count
    $clear.Add_Click({ Clear-RecapHistory; Sync-RecapPage })
    $pg.AutoScrollPosition = New-Object Drawing.Point(0, (-$scroll.Y))
}

# -Shots: the card at rest, drawn to a picture (never on the screen). The data is an example.
function Save-RecapShots([string]$Dir) {
    $i = New-RecapInfo ([pscustomobject]@{ Name = 'Fortnite'; Sec = 8040; Fps = 212; Clips = 4; Shots = 2; Videos = 0 }) 11820
    $bmp = [RecapArt]::Render($i, 4000, [single]0.7)
    try {
        $out = New-Object Drawing.Bitmap $bmp.Width, $bmp.Height
        $g = [Drawing.Graphics]::FromImage($out)
        try { [Backdrop]::Paint($g, (New-Object Drawing.Rectangle 0, 0, $out.Width, $out.Height), 0); $g.DrawImageUnscaled($bmp, 0, 0) } finally { $g.Dispose() }
        $out.Save((Join-Path $Dir 'RecapCard.png'), [Drawing.Imaging.ImageFormat]::Png); $out.Dispose()
    } finally { $bmp.Dispose() }
}
