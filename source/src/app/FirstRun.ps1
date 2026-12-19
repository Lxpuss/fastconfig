# First-run screen "Which games do you play?" (shown once; Settings > My games > Change opens it again), the Home
# "Game" selector, and what the pages show for the active game. Logic and data: src\core\Games.ps1.

. (Get-PreParsedScript (Join-Path $PSScriptRoot 'Onboarding.ps1'))   # the steps themselves
. (Get-PreParsedScript (Join-Path $PSScriptRoot 'GameSafety.ps1'))

function Get-TitleBarHeight { foreach ($c in $script:Form.Controls) { if ($c -is [TitleBar]) { return $c.Height } }; return 44 }

function Show-FirstRunIfNeeded { if (-not [bool]$script:Store.settings.firstRunDone) { Show-FirstRun } }

# Full-window screen over the sidebar and the pages (the title bar stays). -Edit: Settings > My games.
function Show-FirstRun([switch]$Edit, [switch]$Replay) {
    Close-FirstRun
    $f = $script:Form; $u = $script:UI
    $top = Get-TitleBarHeight
    $pn = New-Object Windows.Forms.Panel; $pn.BackColor = [Th]::Bg
    $pn.SetBounds(0, $top, $f.ClientSize.Width, $f.ClientSize.Height - $top); $pn.Anchor = 'Top, Bottom, Left, Right'   # i18n-ok
    $f.Controls.Add($pn); $pn.BringToFront()
    if ($u.Toast) { $u.Toast.BringToFront() }   # toasts stay visible (they let clicks through)
    $u.FrPanel = $pn
    if (Get-Command Fit-WindowToScreen -ErrorAction SilentlyContinue) { Fit-WindowToScreen }   # small screen: the panel scrolls (src\app\MainWindow.ps1)
    $script:FrReplay = [bool]$Replay   # replay from Settings: Skip changes nothing
    $script:FrEdit = [bool]$Edit; $script:FrStep = ''; $script:FrLang = $null
    $script:FrSel = New-Object Collections.Generic.List[string]
    if ($Edit -or $Replay) { foreach ($i in @(Get-SelectedGameIds)) { $script:FrSel.Add($i) } }
    elseif (Test-FortnitePart) { $script:FrSel.Add('fortnite') }   # preselected (Skip picks it too); without its plugin nothing is preselected
    $script:FrPending = [ordered]@{}   # other games picked here: id -> { Name, Path }, added on Finish / Save
    $u.FrQ = $null; $u.FrInter = $null; $u.FrTiles = [ordered]@{}
    Initialize-FirstRunState
    # closing or hiding the window puts back whatever a step is trying on the real screen
    if (-not $script:FrHooked) {
        $script:FrHooked = $true
        $f.Add_FormClosing({ if (Test-FirstRunShown) { Stop-FirstRunLive } })
        $f.Add_VisibleChanged({ if (-not $script:Form.Visible -and (Test-FirstRunShown)) { Stop-FirstRunLive } })
    }
    Add-FirstRunFrame $pn
    if ($Edit) { Set-FirstRunStep 'games' } elseif (Test-FirstRunLanguageStep) { Set-FirstRunLanguageStep } else { Start-FirstRunQuestions }
    if (-not $Edit) { [Intro]::Setup($pn, (Tx "Let's set you up")) }   # also its replay from Settings (src\ui\Intro.cs)
}

# ---------- First run, step 0: Language / Langue (I0, src\core\I18n.ps1) ----------
# Shown before the games question when no language was ever chosen. Not shown when a language is pinned for this run
# ($env:TRYHARD_LANG: tests, -Shots -Lang) nor in preview mode; $script:FrLangStepForce = $true / $false overrides (tests).
# Same language as now: saved, the first run goes on. Another one: saved, FastConfig restarts in it and the first run
# starts again at the games question (firstRunDone is still false, language is set now).
function Test-FirstRunLanguageStep {
    if ($null -ne $script:FrLangStepForce) { return [bool]$script:FrLangStepForce }
    if (-not $script:UiLanguagePicker) { return $false }   # V1: English only (src\core\I18n.ps1)
    return (-not $script:Headless) -and (-not $env:TRYHARD_LANG) -and -not (Get-UiLanguageSetting)
}
function Set-FirstRunLanguageStep {
    $u = $script:UI; if (-not (Test-FirstRunShown)) { return }
    $script:FrStep = 'language'; Clear-FirstRunQuestion
    if (-not $script:FrLang) { $script:FrLang = Get-UiLanguage }   # preselected: the Windows display language
    $u.FrBack.Visible = $false; $u.FrSkip.Visible = $false
    $u.FrGo.Text = Tx 'Next'; $u.FrGo.Enabled = $true; $u.FrGo.Invalidate()
    $u.FrBand.Set('', 'Language / Langue', '')   # i18n-ok
    $pn = $u.FrPanel
    $q = New-Object Windows.Forms.Panel; $q.BackColor = [Th]::Bg; $q.SetBounds(310, 0, $pn.Width - 310, 576); $pn.Controls.Add($q); $q.SendToBack(); $u.FrQ = $q
    # both languages on purpose: the player may not read the current one
    [void](Add-Text $q "Pick the language of FastConfig. / Choisis la langue de FastConfig." 40 80 650 22 10 'Muted')   # i18n-ok
    $subs = @{ en = 'FastConfig in English'; fr = "FastConfig en fran$([char]0x00E7)ais" }   # i18n-ok (each in its own language)
    $u.FrLangTiles = [ordered]@{}
    $i = 0
    foreach ($c in @(Get-UiLanguageChoices)) {
        $tile = New-Object OverTile; $tile.SetBounds(40 + $i * 330, 130, 320, 160); $q.Controls.Add($tile)
        $nm = Add-Text $tile $c.Name 20 18 280 30 13 'Text' -Bold; $nm.Font = [Th]::H(13)
        $ds = Add-Text $tile ([string]$subs[$c.Id]) 20 60 280 60 10 'Muted'
        $tile.Selected = ($script:FrLang -ceq $c.Id)
        foreach ($x in @($tile, $nm, $ds)) { $x.Tag = $c.Id; $x.Cursor = [Windows.Forms.Cursors]::Hand; $x.Add_Click({ Select-FirstRunLanguage ([string]$this.Tag) }) }
        $u.FrLangTiles[$c.Id] = $tile
        $i++
    }
    $u.FrLangHint = Add-Text $q '' 40 310 650 22 10 'Muted'
    Update-FirstRunLanguageHint
}
function Update-FirstRunLanguageHint {
    $u = $script:UI; if (-not $u.FrLangHint -or $u.FrLangHint.IsDisposed) { return }
    $u.FrLangHint.Text = if ($script:FrLang -ceq (Get-UiLanguage)) { '' } elseif ($script:FrLang -ceq 'fr') { "FastConfig red$([char]0x00E9)marre en fran$([char]0x00E7)ais." } else { 'FastConfig restarts in English.' }   # i18n-ok (said in the language picked)
}
function Select-FirstRunLanguage([string]$Id) {
    $u = $script:UI; if (-not (Test-FirstRunShown) -or $script:FrStep -ne 'language') { return }
    if (-not (ConvertTo-UiLanguageId $Id)) { return }
    $script:FrLang = $Id
    foreach ($k in @($u.FrLangTiles.Keys)) { $u.FrLangTiles[$k].Selected = ($k -ceq $Id); $u.FrLangTiles[$k].Invalidate() }
    Update-FirstRunLanguageHint
}
# Next on step 0. Returns 'continue' (same language: games question), 'restart' (quitting to restart) or 'failed'.
function Complete-FirstRunLanguage {
    $u = $script:UI
    $r = Set-UiLanguage $script:FrLang
    if ($r.RestartNeeded) {
        $rr = Restart-FastConfig
        if ($rr.Ok) { Close-FirstRun; Invoke-UiQuit $true; return 'restart' }
        Show-Toast $rr.Message 2
        return 'failed'
    }
    $u.FrLangTiles = $null; $u.FrLangHint = $null
    Start-FirstRunQuestions
    return 'continue'
}

function Close-FirstRun {
    $u = $script:UI
    if ($u.FrPanel) {
        Stop-FirstRunLive
        if ($script:ThemePreview) { Restore-AppTheme }   # a look tried and not kept
        $p = $u.FrPanel; $u.FrPanel = $null; $u.FrTiles = $null; $u.FrQ = $null; $u.FrInter = $null
        $p.Parent.Controls.Remove($p); $p.Dispose()
        Start-DueUpdateCheck   # 'Yes' to the internet question: the check waits for the end of the first run
    }
}
function Test-FirstRunShown { [bool]($script:UI.FrPanel -and -not $script:UI.FrPanel.IsDisposed) }

# The games the picker can offer by name: the catalog, the listed games, the player's own games (saved, then picked here).
# Not the "Add a game (.exe)" button: that one is not a game.
function Get-FirstRunEntries {
    $l = New-Object Collections.Generic.List[object]
    foreach ($g in @($script:GameCatalog) + @($script:GameListedAll)) { $l.Add([pscustomobject]@{ Id = $g.id; Name = $g.name; Exes = @($g.exes) }) }
    foreach ($p in @($script:Store.settings.gameProfiles | Where-Object { $_ -and -not (Get-CatalogGame $_.id) -and -not (Test-ListOnlyProfile $_) })) {
        if ($script:FrEdit -or $script:FrReplay) { $l.Add([pscustomobject]@{ Id = $p.id; Name = [string]$p.name; Exes = @([string]$p.id -replace '^exe:', '') }) }
    }
    foreach ($k in $script:FrPending.Keys) { $l.Add([pscustomobject]@{ Id = $k; Name = $script:FrPending[$k].Name; Exes = @([string]$k -replace '^exe:', '') }) }
    return $l.ToArray()
}

# What to put in the games step's tiles: Fortnite is its own toggle, the other picked games are removable chips.
# The games the first run goes on with: the picked ones, or (nothing picked) what the app falls back to.
function Get-FirstRunEffectiveGames { if ($script:FrSel.Count) { return @($script:FrSel) }; return @(Get-SelectedGameIds) }

# Up to $Max known games that match what was typed (name, id or process name), best first; picked ones are left out.
# "fort" = Fortnite, "valo" = Valorant, "cs" = Counter-Strike 2 (by its process name).
function Get-GamePickerMatches([string]$Query, [int]$Max = 5) {
    $q = ([string]$Query).ToLowerInvariant() -replace '[^a-z0-9]', ''
    if (-not $q) { return @() }
    $hits = New-Object Collections.Generic.List[object]
    foreach ($e in @(Get-FirstRunEntries)) {
        if ($script:FrSel.Contains($e.Id)) { continue }
        $n = ([string]$e.Name).ToLowerInvariant() -replace '[^a-z0-9]', ''
        $rank = 9
        if ($n.StartsWith($q)) { $rank = 0 }
        elseif (([string]$e.Name).ToLowerInvariant() -match ('(^|[^a-z0-9])' + [regex]::Escape($q))) { $rank = 1 }
        elseif ($n.Contains($q)) { $rank = 2 }
        else { foreach ($x in @($e.Exes) + @([string]$e.Id)) { if ((([string]$x).ToLowerInvariant() -replace '[^a-z0-9]', '').StartsWith($q)) { $rank = 3; break } } }
        if ($rank -lt 9) { $hits.Add([pscustomobject]@{ Id = $e.Id; Name = $e.Name; Rank = $rank }) }
    }
    return @($hits | Sort-Object Rank, Name | Select-Object -First $Max)
}

# The games step is ONE picker (first run, Settings > Add a game, Game page > Add a game): Fortnite toggle, "Add a game (.exe)",
# the other picked games as removable chips; when asked ($script:FrEdit) a small search for the other known games.
# Builds the chips that are missing, lays everything out, and shows what is picked.
function Update-FirstRunTiles {
    $u = $script:UI; if (-not (Test-FirstRunShown) -or $script:FrStep -ne 'games' -or -not $u.FrFort) { return }
    $u.FrFort.Selected = $script:FrSel.Contains('fortnite')
    # picked games other than Fortnite
    $extras = @($script:FrSel | Where-Object { $_ -ne 'fortnite' })
    foreach ($k in @($u.FrTiles.Keys)) { if ($k -ne 'fortnite' -and $extras -notcontains $k) { $x = $u.FrTiles[$k].Tile; $u.FrTiles.Remove($k); $u.FrQ.Controls.Remove($x); $script:FrTrash += $x } }   # disposed later: its own click may be running
    $top = $u.FrPickTop; $avail = 366 - $top - 4
    $pitch = [int][Math]::Min(40, [Math]::Floor($avail / [Math]::Max(1, 1 + [Math]::Floor(($extras.Count - 1) / 4))))
    $pitch = [Math]::Max(30, $pitch)
    $x0 = 40; $y = $top; $cw = 0
    foreach ($id in $extras) {
        if (-not $u.FrTiles.Contains($id)) {
            $t = New-Object OnbChip; $t.Tag = $id; $t.Title = (Get-FirstRunGameName $id); $t.AccessibleName = (Tx 'Remove {0}' $t.Title); $t.Removable = $true
            $t.Add_Click({ Select-FirstRunTile ([string]$this.Tag) })
            $u.FrQ.Controls.Add($t)
            $u.FrTiles[$id] = [pscustomobject]@{ Tile = $t; Name = $t }
        }
        $t = $u.FrTiles[$id].Tile
        $w = [Math]::Min(300, $t.FitWidth())
        if ($x0 + $w -gt 690) { $x0 = 40; $y += $pitch }
        $t.SetBounds($x0, $y, $w, $pitch - 4); $t.Selected = $true; $t.Visible = $true
        $x0 += $w + 8
    }
    $u.FrTiles['fortnite'] = [pscustomobject]@{ Tile = $u.FrFort; Name = $u.FrFort }
    if ($u.FrNone) { $u.FrNone.Visible = ($extras.Count -eq 0) }
    Update-GamePickerMatches
    $u.FrGo.Enabled = ($script:FrSel.Count -gt 0 -or -not $script:FrEdit)
    $u.FrGo.Invalidate()
    Update-FirstRunWarnings
}

# The search results (Settings only): up to 5 chips, each with its mark ("Checked" / "Not checked").
function Update-GamePickerMatches {
    $u = $script:UI; if (-not $u.FrSearch) { return }
    foreach ($c in @($u.FrMatchChips)) { if ($c) { $u.FrQ.Controls.Remove($c); $script:FrTrash += $c } }
    $u.FrMatchChips = @()
    $m = @(Get-GamePickerMatches ([string]$u.FrSearch.Text) 5)
    $q = [string]$u.FrSearch.Text
    $x0 = 40; $y = 140
    foreach ($e in $m) {
        $t = New-Object OnbChip; $t.Tag = $e.Id; $t.Title = $e.Name; $t.Plus = $true; $t.AccessibleName = (Tx 'Add {0}' $e.Name)
        $t.Sub = $(if (Test-SafetyConfirmed $e.Id) { Tx 'Checked' } else { Tx 'Not checked' })
        $t.Add_Click({ Select-FirstRunTile ([string]$this.Tag); Reset-GamePickerSearch })
        $u.FrQ.Controls.Add($t)
        $w = [Math]::Min(330, $t.FitWidth())
        if ($x0 + $w -gt 690) { $x0 = 40; $y += 40 }
        $t.SetBounds($x0, $y, $w, 34)
        $x0 += $w + 8
        $u.FrMatchChips += $t
    }
    if ($u.FrSearchHint) { $u.FrSearchHint.Text = $(if ($m.Count) { Tx 'Enter adds the first one.' } elseif ($q.Trim()) { Tx 'No known game with that name. Use Add a game (.exe).' } else { Tx 'Type a game name: fort, valo, cs2...' }) }
}
function Reset-GamePickerSearch { $u = $script:UI; if ($u.FrSearch) { $u.FrSearch.Text = ''; Update-GamePickerMatches; $u.FrSearch.Box.Focus() } }

# One click on a tile: picks / unpicks it. "Other game" asks for the .exe ($Path: tests and -Shots, no dialog).
function Select-FirstRunTile([string]$Id, [string]$Path = '') {
    if (-not (Test-FirstRunShown)) { return }
    if ($Id -eq 'add') {
        if (-not $Path) {
            if ($script:Headless) { return }
            $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = (Tx 'Game (*.exe)') + '|*.exe'; $d.Title = Tx 'Pick the game''s .exe'
            if ($d.ShowDialog($script:Form) -ne 'OK') { return }
            $Path = $d.FileName
        }
        $p = ConvertTo-GamePath $Path
        if (-not $p -or -not (& $script:GamesIO.Exists $p)) { Show-Toast (Tx 'Pick the game''s .exe file') 2; return }
        $exe = ConvertTo-ExeName $p
        $cat = $script:GameCatalog | Where-Object { @($_.exes) -contains $exe } | Select-Object -First 1
        if (-not $cat -and -not (Find-GameProfile (New-CustomGameId $p))) { $cat = $script:GameListedAll | Where-Object { @($_.exes) -contains $exe } | Select-Object -First 1 }
        if ($cat) { $Id = $cat.id; Show-Toast (Tx 'That is {0}: picked' $cat.name) 1 }
        else {
            $Id = New-CustomGameId $p
            if (-not $Id) { Show-Toast (Tx 'This file name cannot be used') 2; return }
            if (-not (Find-GameProfile $Id) -and -not $script:FrPending.Contains($Id)) { $script:FrPending[$Id] = [pscustomobject]@{ Name = (Get-CleanGameText (Get-CustomGameName $p) 40); Path = $p } }
            elseif ($script:FrPending.Contains($Id)) { $script:FrPending[$Id].Path = $p }
        }
        if (-not $script:FrSel.Contains($Id)) { $script:FrSel.Add($Id) }
    } elseif ($script:FrSel.Contains($Id)) { [void]$script:FrSel.Remove($Id) }
    else { $script:FrSel.Add($Id) }
    Update-FirstRunTiles
}

# "Skip setup" / "Close setup": replay changes nothing; the first time keeps Fortnite and the default menu.
function Invoke-FirstRunSkip {
    if (-not (Test-FirstRunShown) -or $script:FrStep -eq 'net') { return }   # the internet question wants an answer
    if ($script:FrReplay -or $script:FrEdit) { Close-FirstRun; return }
    Stop-FirstRunLive
    $old = Get-ActiveGameId
    if (Test-FortnitePart) { [void](Complete-GameSelection @('fortnite')) } else { [void](Complete-GameSelection @() -AllowEmpty) }
    if (Get-Command Set-ModulesForGames -ErrorAction SilentlyContinue) { Set-ModulesForGames @('fortnite') }
    # the same menu as the default answers (Fortnite, stretched, both), not the old fixed one
    if (Get-Command Get-SetupPicks -ErrorAction SilentlyContinue) {
        $pk = Get-SetupPicks @('fortnite') 'both' 'stretched'
        Set-ModuleSettingList 'modulesFav' @($pk.Modules); Set-ModuleSettingList 'menuOrder' @($pk.Modules); Save-Store
        if (Get-Command Update-NavLayout -ErrorAction SilentlyContinue) { try { Update-NavLayout } catch { } }
    }
    Close-FirstRun
    Update-ActiveGameAfterSelection $old
}

# Finish / Save: other games picked here are added, the choice is stored, the pages follow it.
function Invoke-FirstRunDone {
    if (-not (Test-FirstRunShown)) { return }
    if ($script:FrSel.Count -eq 0 -and $script:FrEdit) { return }   # Settings: at least one game; the first run goes on without
    $ids = New-Object Collections.Generic.List[string]
    foreach ($id in $script:FrSel) {
        if ($script:FrPending.Contains($id)) {
            $r = Add-CustomGame $script:FrPending[$id].Path
            if ($r.Ok) { if (-not $ids.Contains($r.Id)) { $ids.Add($r.Id) } } else { Show-Toast "$($script:FrPending[$id].Name): $($r.Message)" 2 }
        } else { $ids.Add($id) }
    }
    $old = Get-ActiveGameId
    if (-not (Complete-GameSelection $ids.ToArray() -AllowEmpty:(-not $script:FrEdit))) { return }
    if ($script:FrEdit) {
        if ($ids.Contains('fortnite') -and -not (Test-FortnitePart) -and @(Get-PluginsWanted) -notcontains 'fortnite') { Show-Toast (Tx 'For Fortnite''s own settings, install the Fortnite plugin in the Library.') }
        Update-ActiveGameAfterSelection $old; Close-FirstRun; return
    }
    # no game picked: the answers go to what the app falls back to (Fortnite), without marking it as picked
    $go = if ($ids.Count) { $ids.ToArray() } else { [string[]]@(Get-SelectedGameIds) }
    try { Save-FirstRunAnswers $go $old }
    catch { Write-Log ERROR "First run, finish: $($_.Exception.ToString())"; Show-Toast (Tx 'Setup could not save everything. Details in the log.') 2 }
    [Intro]::Finish($script:Form, [Action]{ Close-FirstRun; Show-Page 'Home' })
    if (Test-Path Function:\Start-PluginAutoInstall) { try { Start-PluginAutoInstall } catch { Write-Log WARN "Plugin install: $($_.Exception.Message)" } }
}

# V1: facts of the primary screen, used by the screen step.
function Get-ScreenFacts {
    $r = [pscustomobject]@{ W = 0; H = 0; Hz = 0; Text = '' }
    try {
        $n = @(Get-NativeResolution); $r.W = [int]$n[0]; $r.H = [int]$n[1]
        $hz = @(& $script:DisplayIO.Modes '' | Where-Object { $_.W -eq $r.W -and $_.H -eq $r.H } | ForEach-Object { [int]$_.Hz } | Sort-Object -Descending)
        if ($hz.Count) { $r.Hz = $hz[0] }
    } catch { }
    if ($r.W -gt 0) { $dim = "$($r.W) $([char]0x00D7) $($r.H)"; $r.Text = if ($r.Hz -gt 1) { Tx 'Your screen: {0} at {1} Hz' $dim $r.Hz } else { Tx 'Your screen: {0}' $dim } }
    return $r
}

# The active game was left out: the first picked game is loaded.
function Update-ActiveGameAfterSelection([string]$OldId) {
    $new = Get-ActiveGameId
    if ($new -ne $OldId) { if (-not (Switch-ActiveGame $new -From $OldId -Quiet)) { $script:Store.settings.activeGame = $new; Save-Store } }
    else { $script:Store.settings.activeGame = $new; Save-Store }
    Sync-GameGating
}

# Home "Game" selector or a game that starts: loads that game's last preset and switches. Refused while Tryhard is on.
function Switch-ActiveGame([string]$Id, [string]$From = '', [switch]$Quiet) {
    if ($script:Busy) { return $false }
    if ($script:Store.state.active) {
        if (-not $Quiet) { Show-Toast (Tx 'Go back to normal first, then change game') 2 }
        Sync-GameGating
        return $false
    }
    if (Get-Command Flush-StoreSave -ErrorAction SilentlyContinue) { Flush-StoreSave }
    $p = Switch-GameProfile $Id $script:Cur $From
    if (-not $p) { Sync-GameGating; return $false }
    $script:Cur = $p
    Save-Working; Save-Store
    Refresh-PresetList; Sync-UiFromProfile; Sync-GameGating
    if (-not $Quiet) { Show-Toast (Tx 'Game: {0}' (Get-ActiveGame).Name) 1 }
    return $true
}

# 2 s tick (Invoke-Tick): is the active game running, and did another picked game just start?
function Invoke-GameDetectTick($Names) {
    $script:ActiveGameRunning = Test-GameRunning (Get-ActiveGame) $Names
    if ($script:Headless) { return }   # -Shots / tests: the real games never change anything
    $id = Step-GameDetect $Names ([bool]$script:Store.state.active -or [bool]$script:Busy)
    if ($id -and @(Get-SelectedGameIds).Count -gt 1 -and (Switch-ActiveGame $id -Quiet)) {
        $script:ActiveGameRunning = $true
        Show-Toast (Tx '{0} started: its setup is loaded' (Get-ActiveGame).Name) 1
    }
}

# ---------- Home ----------
function Add-HomeGameSelector($Card) {
    $u = $script:UI
    $u.HomeGameLbl = Add-Text $Card (Tx 'Game') 470 8 60 32 9.5 'Muted'; $u.HomeGameLbl.TextAlign = 'MiddleRight'
    $u.HomeGame = Add-Combo $Card @() 538 8 200
    $u.HomeGame.Height = 32
    $u.HomeGame.Add_SelectionChangeCommitted({
        if ($script:Loading) { return }
        $ids = @(Get-SelectedGameIds); $i = $script:UI.HomeGame.SelectedIndex
        if ($i -ge 0 -and $i -lt $ids.Count) { [void](Switch-ActiveGame $ids[$i]) }
    })
    Sync-GameGating
}

# ---------- Settings ----------
# Settings > General: one row, "My games  Fortnite, ...  [Change]" (the first-run screen opens in edit mode).
function Add-MyGamesRow($Card, [int]$Y) {
    $u = $script:UI
    $l = Add-Text $Card (Tx 'My games') 22 $Y 120 34 10 'Text'; $l.TextAlign = 'MiddleLeft'
    $u.MyGamesList = Add-Text $Card '' 150 $Y 440 34 9.5 'Muted'; $u.MyGamesList.AutoEllipsis = $true; $u.MyGamesList.TextAlign = 'MiddleRight'
    $u.MyGamesBtn = Add-Btn $Card (Tx 'Add a game') 598 $Y 140 34   # the same picker as the first setup: tick games, or "Other game (.exe)"
    $u.MyGamesBtn.Add_Click({ Show-FirstRun -Edit })
}

# What the pages show for the picked games and the active one (called after any game change).
# The Settings part of the gating (also all that building the Settings page needs: the rest is already in step).
function Sync-SettingsGames {
    $u = $script:UI
    $ids = @(Get-SelectedGameIds); $ag = Get-ActiveGame
    if ($u.SLaunch -and $ag) { $u.SLaunch.Text = Tx 'Launch {0} after activating' $ag.Name; $u.SLaunch.Invalidate() }
    if ($u.MyGamesList) { $u.MyGamesList.Text = (@($ids | ForEach-Object { (Get-GameInfo $_).Name }) -join ", ") }
    if ($u.SSafetyCard -and (Test-Path Function:\Sync-SafetyCard)) { Sync-SafetyCard }
}
function Sync-GameGating {
    $u = $script:UI
    $ids = @(Get-SelectedGameIds); $ag = Get-ActiveGame
    if ($u.HomeGame) {
        $was = $script:Loading; $script:Loading = $true
        try {
            Set-ComboItems $u.HomeGame ([string[]]@($ids | ForEach-Object { (Get-GameInfo $_).Name }))
            $u.HomeGame.SelectedIndex = [Array]::IndexOf([string[]]$ids, [string]$ag.Id)
        } finally { $script:Loading = $was }
        $multi = $ids.Count -gt 1
        $u.HomeGame.Visible = $multi; $u.HomeGameLbl.Visible = $multi
    }
    # Home: "Fortnite graphics" only for a game that has it; each game gets its own section (src\app\Pages.ps1)
    $gfx = Test-GameFeature 'graphics'
    if (-not $gfx -and $script:Cur -and $script:Cur.mGfx) { $script:Cur.mGfx = $false; Save-Working }
    if (Test-Path Function:\Update-LaunchAccountCombo) { Update-LaunchAccountCombo }   # Epic accounts: Fortnite only
    if (Test-Path Function:\Update-HomeLayout) { Update-HomeLayout }
    Sync-SettingsGames
    if ($u.NavGame) { $u.NavGame.AutoEllipsis = $true }
    # While Home itself is being built (Add-HomeGameSelector) the window is not complete yet: its nav, Library and hero are brought
    # up to date once, by the Sync-UiFromProfile that follows the build (about 0.3 s of start-up work thrown away otherwise).
    if ($script:HomeBuilding) { return }
    if (Test-Path Function:\Sync-ModulesPage) { Sync-ModulesPage }   # modules that need a game follow the picked games
    Update-NavLayout
    Update-Ui
}

# ---------- -Shots ----------
function Save-FormShot([string]$Dir, [string]$Name) {
    foreach ($i in 1..28) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 25 }; [Windows.Forms.Application]::DoEvents()   # animations end before the picture
    $bmp = New-Object Drawing.Bitmap $script:Form.Width, $script:Form.Height
    $script:Form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $script:Form.Width, $script:Form.Height))
    # DrawToBitmap ignores the order of sibling controls: the first-run screen is drawn again on top
    if ($script:Side) { $s = $script:Side; $s.DrawToBitmap($bmp, (New-Object Drawing.Rectangle $s.Left, $s.Top, $s.Width, $s.Height)) }
    if (Test-MenuEditorShown) { $p = $script:UI.MenuPanel; $at = $script:Form.PointToClient($p.PointToScreen([Drawing.Point]::Empty)); $p.DrawToBitmap($bmp, (New-Object Drawing.Rectangle $at.X, $at.Y, $p.Width, $p.Height)); $s = $script:Side; $s.DrawToBitmap($bmp, (New-Object Drawing.Rectangle $s.Left, $s.Top, $s.Width, $s.Height)) }
    if (Test-FirstRunShown) { $p = $script:UI.FrPanel; $p.DrawToBitmap($bmp, (New-Object Drawing.Rectangle $p.Left, $p.Top, $p.Width, $p.Height)) }
    $bmp.Save((Join-Path $Dir "$Name.png"), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
}
# First-run screen (empty, then Fortnite + an other game picked), Home with two games, an other game active, Settings.
# The "game" is an empty file in the shots folder: it is never started.
function Save-GamesShots([string]$Dir) {
    $fake = Join-Path $Dir 'fake-game\cs2.exe'
    New-Item -ItemType Directory -Force (Split-Path $fake -Parent) | Out-Null
    [IO.File]::WriteAllBytes($fake, [byte[]]@())
    Show-Page 'Home'; Show-FirstRun
    foreach ($id in @(Get-FirstRunSteps)) {
        Set-FirstRunStep $id
        if ($id -eq 'games') { Select-FirstRunTile 'add' $fake }
        Save-FormShot $Dir "FirstRun-$id"   # i18n-ok
    }
    Invoke-FirstRunDone; Close-FirstRun
    Show-Page 'Home'; Save-FormShot $Dir 'Home-games'   # i18n-ok
    [void](Switch-ActiveGame 'cs2' -Quiet); Show-Page 'Home'; Save-FormShot $Dir 'Home-other-game'   # i18n-ok
    Show-Page 'Settings'; Save-FormShot $Dir 'Settings-games'   # i18n-ok
    Show-FirstRun -Edit; Save-FormShot $Dir 'MyGames-edit'; Close-FirstRun   # i18n-ok
    [void](Switch-ActiveGame 'fortnite' -Quiet); [void](Complete-GameSelection @('fortnite')); Sync-GameGating
}
