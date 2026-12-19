# Fortnite plugin: the first run's Fortnite steps (rendering mode; Epic Games folder).

# ---------- Fortnite's rendering mode ----------
function Add-FirstRunRender($q) {
    $u = $script:UI
    $u.FrChoice = @{}; $y = 76
    foreach ($o in @(@('es31', (Tx 'Performance (recommended)'), (Tx 'The most frames. The one most players use.')),
                     @('sm6', ('DirectX' + ' 12'), (Tx 'The best looking picture, on a recent graphics card.')),
                     @('', (Tx 'Leave as in game'), (Tx 'FastConfig does not touch it.')))) {
        $t = Add-FirstRunTileControl $q ([string]$o[1]) ([string]$o[2]) 40 $y 650 68 ('r' + $o[0])
        $t.Add_Click({ Select-FirstRunRender (([string]$this.Tag).Substring(1)) })
        $u.FrChoice['r' + $o[0]] = $t; $y += 80
    }
    Update-FirstRunRender
}

function Update-FirstRunRender { $u = $script:UI; foreach ($k in @($u.FrChoice.Keys)) { $u.FrChoice[$k].Selected = ($null -ne $script:Fr.Render -and $k -ceq ('r' + $script:Fr.Render)) } }

function Select-FirstRunRender([string]$Value) { $script:Fr.Render = $Value; Update-FirstRunRender }

# ---------- Epic Games Launcher ----------
function Add-FirstRunEpic($q) {
    $u = $script:UI
    $u.FrEpicState = Add-FirstRunLine $q '' 76
    $u.FrEpicPath = Add-Text $q '' 40 102 650 46 11.5 'Text' -Bold; $u.FrEpicPath.AutoEllipsis = $true
    $b = Add-Btn $q (Tx 'Choose another folder') 40 162 220 38
    $b.Add_Click({ Select-FirstRunEpicFolder })
    [void](Add-FirstRunLine $q (Tx 'FastConfig uses this folder to find the launcher that starts Fortnite. Not sure? Leave it as it is, or skip: nothing else changes.') 224 50)
    Update-FirstRunEpic
}

function Update-FirstRunEpic {
    $u = $script:UI; if (-not $u.FrEpicState) { return }
    $x = $script:Fr
    $path = $x.Epic; $state = Tx 'Chosen'
    if (-not $path) {
        $path = [string]$script:Store.settings.epicPath
        if (-not $path) { $path = Find-EpicLauncherFolder ''; $state = Tx 'Found' }
    }
    if (-not $path) { $state = Tx 'Not found in the usual place'; $path = Tx 'Choose its folder if it is installed elsewhere' }
    $u.FrEpicState.Text = $state; $u.FrEpicPath.Text = $path
}

function Select-FirstRunEpicFolder([string]$Path = '') {
    if (-not $Path) {
        if ($script:Headless) { return }
        $d = New-Object Windows.Forms.FolderBrowserDialog; $d.Description = Tx 'Pick the Epic Games folder'
        if ($d.ShowDialog($script:Form) -ne 'OK') { return }
        $Path = $d.SelectedPath
    }
    if (-not (Find-EpicLauncherFolder $Path)) { Show-Toast (Tx 'No Epic Games Launcher in that folder') 2; return }
    $script:Fr.Epic = $Path
    Update-FirstRunEpic
}
