# Sensitivity converter (WP8, a Tool: no switch, nothing runs, nothing is written to any game or file).
# Pick the game you know, type your sensitivity and DPI, pick the other game: the result is the number that gives the
# same turn per cm of mouse travel, plus the cm per 360. Maths and yaw table: src\core\Sensitivity.ps1 (pure, tested).
# Handlers are not closures: they read $script:UI and call script functions.

$script:SensUi = @{ From = 0; To = 2; Loading = $false }   # indexes of Get-SensGames (defaults: Fortnite -> Valorant)
$script:SensCopied = $null                                  # tests / -Shots: what Copy would have put in the clipboard

function Build-SensitivityPage($pg) {
    $u = $script:UI
    $u.SensPage = $pg
    [void](Add-PageHeader $pg (Tx 'Sensitivity') (Tx 'Same aim in another game.'))
    $games = @(Get-SensGames)

    $sw = Add-Btn $pg (Tx 'Swap games') 676 28 124 32
    $sw.Add_Click({ Switch-SensGames })

    # --- From
    $a = Add-Card $pg '' 40 96 372 214
    [void](Add-Caption $a (Tx 'From' -C sens) 22 16 200)
    $u.SensFromGame = New-Object TCombo; $u.SensFromGame.SetBounds(22, 44, 328, 36)
    foreach ($g in $games) { [void]$u.SensFromGame.Items.Add((Get-SensGameName $g)) }
    $a.Controls.Add($u.SensFromGame)
    [void](Add-Text $a (Tx 'Sensitivity') 22 94 150 18 9 'Muted')
    $u.SensIn = New-Object TInput; $u.SensIn.SetBounds(22, 114, 150, 36); $u.SensIn.Placeholder = (Tx 'e.g. 0.4'); $a.Controls.Add($u.SensIn)
    [void](Add-Text $a (Tx 'Mouse DPI') 200 94 150 18 9 'Muted')
    $u.SensDpiIn = New-Object TInput; $u.SensDpiIn.SetBounds(200, 114, 150, 36); $u.SensDpiIn.Text = '800'; $a.Controls.Add($u.SensDpiIn)
    $u.SensFromNote = Add-Text $a '' 22 164 328 36 8.5 'Muted'

    # --- To
    $b = Add-Card $pg '' 428 96 372 214
    [void](Add-Caption $b (Tx 'To' -C sens) 22 16 200)
    $u.SensToGame = New-Object TCombo; $u.SensToGame.SetBounds(22, 44, 328, 36)
    foreach ($g in $games) { [void]$u.SensToGame.Items.Add((Get-SensGameName $g)) }
    $b.Controls.Add($u.SensToGame)
    [void](Add-Text $b (Tx 'Mouse DPI') 22 94 150 18 9 'Muted')
    $u.SensDpiOut = New-Object TInput; $u.SensDpiOut.SetBounds(22, 114, 150, 36); $u.SensDpiOut.Text = '800'; $b.Controls.Add($u.SensDpiOut)
    $u.SensToNote = Add-Text $b '' 22 164 328 36 8.5 'Muted'

    # --- result
    $r = Add-Card $pg '' 40 322 760 168
    $u.SensResCard = $r
    $u.SensResCap = Add-Text $r (Tx 'Your sensitivity') 22 18 500 20 9.5 'Muted'
    $u.SensResult = Add-Text $r '-' 20 42 400 62 34 'Muted' -Bold
    $u.SensCopy = Add-PrimaryBtn $r (Tx 'Copy') 600 54 138 40; $u.SensCopy.Enabled = $false
    $u.SensCopy.Add_Click({ Copy-SensResult })
    $u.SensDiv = Add-Divider $r 22 112 716
    $u.SensCm = Add-Text $r '' 22 124 716 34 9.5 'Text'

    # --- custom yaw (only when a side is 'Custom yaw')
    $c = Add-Card $pg '' 40 502 760 84
    $u.SensCustomCard = $c
    [void](Add-Caption $c (Tx 'Custom yaw') 22 16 200)
    $u.SensYaw = New-Object TInput; $u.SensYaw.SetBounds(22, 38, 150, 36); $u.SensYaw.Placeholder = (Tx 'e.g. 0.022'); $c.Controls.Add($u.SensYaw)
    [void](Add-Text $c (Tx 'Degrees the view turns per mouse count at sensitivity 1. Look it up for your game.') 190 44 548 28 9 'Muted')

    $script:SensUi.Loading = $true
    try { $u.SensFromGame.SelectedIndex = $script:SensUi.From; $u.SensToGame.SelectedIndex = $script:SensUi.To } finally { $script:SensUi.Loading = $false }
    $u.SensFromGame.add_SelectionChangeCommitted({ Update-SensitivityUi })
    $u.SensToGame.add_SelectionChangeCommitted({ Update-SensitivityUi })
    foreach ($t in $u.SensIn, $u.SensDpiIn, $u.SensDpiOut, $u.SensYaw) { $t.Add_TextChanged({ Update-SensitivityUi }) }
    Update-SensitivityUi
}

function Get-SensSelectedIds {
    $u = $script:UI; $g = @(Get-SensGames)
    $f = [Math]::Max(0, [Math]::Min($g.Count - 1, [int]$u.SensFromGame.SelectedIndex)); $t = [Math]::Max(0, [Math]::Min($g.Count - 1, [int]$u.SensToGame.SelectedIndex))
    return @($g[$f].Id, $g[$t].Id)
}

function Switch-SensGames {
    $u = $script:UI; if (-not $u.SensFromGame) { return }
    $f = $u.SensFromGame.SelectedIndex; $t = $u.SensToGame.SelectedIndex
    $u.SensFromGame.SelectedIndex = $t; $u.SensToGame.SelectedIndex = $f
    # the new result becomes the new input: the player can flip back and forth
    $ids = Get-SensSelectedIds
    $r = Convert-Sensitivity $ids[1] $u.SensIn.Text $u.SensDpiIn.Text $ids[0] $u.SensDpiOut.Text $u.SensYaw.Text
    $di = $u.SensDpiIn.Text; $do = $u.SensDpiOut.Text
    $script:SensUi.Loading = $true
    try { if ($r.Ok) { $u.SensIn.Text = $r.Text }; $u.SensDpiIn.Text = $do; $u.SensDpiOut.Text = $di } finally { $script:SensUi.Loading = $false }
    Update-SensitivityUi
}

# Recomputes everything on screen from the inputs (called on every change).
function Update-SensitivityUi {
    $u = $script:UI
    if (-not $u.SensFromGame -or $script:SensUi.Loading) { return }
    $ids = Get-SensSelectedIds
    $gf = Get-SensGame $ids[0]; $gt = Get-SensGame $ids[1]
    $script:SensUi.From = [int]$u.SensFromGame.SelectedIndex; $script:SensUi.To = [int]$u.SensToGame.SelectedIndex
    # only when it says which number to take ('In Valorant: sensitivity.' said nothing)
    $u.SensFromNote.Text = if ($gf.Note -ne 'sensitivity') { Tx 'In {0}: {1}.' (Get-SensGameName $gf) (Tx $gf.Note) } else { '' }
    $u.SensToNote.Text = if ($gt.Note -ne 'sensitivity') { Tx 'In {0}: {1}.' (Get-SensGameName $gt) (Tx $gt.Note) } else { '' }
    $u.SensCustomCard.Visible = ($ids -contains 'custom')
    $r = Convert-Sensitivity $ids[0] $u.SensIn.Text $u.SensDpiIn.Text $ids[1] $u.SensDpiOut.Text $u.SensYaw.Text
    $u.SensResCap.Text = (Tx 'Your {0} sensitivity' (Get-SensGameName $gt))
    if ($r.Ok) {
        $u.SensResult.Text = $r.Text; $u.SensResult.ForeColor = [Th]::Text
        $dpiOut = ConvertTo-SensNumber $u.SensDpiOut.Text
        $u.SensCm.Text = (Tx '{0} cm ({1} in) for a full 360 at {2} DPI. Hip-fire only, not scopes.' (Format-Num ([Math]::Round($r.Cm360, 1)) '0.0') (Format-Num ([Math]::Round($r.Cm360 / 2.54, 1)) '0.0') (Format-Num $dpiOut '0.##'))
        $u.SensCopy.Enabled = $true
    } else {
        $u.SensResult.Text = '-'; $u.SensResult.ForeColor = [Th]::Muted
        $u.SensCm.Text = if (-not $u.SensIn.Text.Trim()) { Tx 'Type your sensitivity to see the result.' } else { $r.Message }
        $u.SensCopy.Enabled = $false
    }
    # nothing typed: one line, no dash and no dead button
    $empty = -not $r.Ok -and -not $u.SensIn.Text.Trim()
    foreach ($x in $u.SensResCap, $u.SensResult, $u.SensCopy, $u.SensDiv) { $x.Visible = -not $empty }
    $u.SensCm.Top = if ($empty) { 20 } else { 124 }; $u.SensCm.Height = if ($empty) { 22 } else { 34 }
    $u.SensResCard.Height = if ($empty) { 62 } else { 168 }; $u.SensResCard.Invalidate()
    $u.SensCustomCard.Top = $u.SensResCard.Bottom + 12
    $u.SensResult.Invalidate(); $u.SensCopy.Invalidate()
}

function Copy-SensResult {
    $u = $script:UI
    $ids = Get-SensSelectedIds
    $txt = Get-SensSummary $ids[0] $u.SensIn.Text $u.SensDpiIn.Text $ids[1] $u.SensDpiOut.Text $u.SensYaw.Text
    if (-not $txt) { Show-Toast (Tx 'Nothing to copy yet') 2; return }
    if ($script:Headless) { $script:SensCopied = $txt; Show-Toast (Tx 'Result copied') 1; return }
    try { [Windows.Forms.Clipboard]::SetText($txt); Show-Toast (Tx 'Result copied') 1; [Fx]::Copied((Tx 'Copied')) } catch { Show-Toast (Tx 'Could not copy') 2 }
}
