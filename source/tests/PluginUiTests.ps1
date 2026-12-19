# Plugins in the window, with no plugin installed: no page shows anything of Fortnite's, the Library's Plugins block
# (internet off / on, a failed and a good download, install from a file) and the automatic install after an update.
# Window off-screen, fake display and download, temp data and plugin folders: nothing real is touched, no request leaves.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tests\PluginUiTests.ps1   (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
$env:TRYHARD_V2 = $null   # checks the product as it ships (V2 features hidden)
$script:Root = Split-Path $PSScriptRoot -Parent
$qaDir = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-pluginui-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force (Join-Path $qaDir 'data'), (Join-Path $qaDir 'local') | Out-Null
$env:TRYHARD_DATA = Join-Path $qaDir 'data'
$env:TRYHARD_PLUGINS = Join-Path $qaDir 'plugins'
$env:LOCALAPPDATA = Join-Path $qaDir 'local'   # no real Fortnite or Epic file is even read
$binCache = Join-Path $script:Root 'bin'
. (Join-Path $PSScriptRoot 'Load-App.ps1')
foreach ($p in (Get-AppLoadList $script:Root 'core')) { . $p }
. (Join-Path $script:Root 'src\native\Loader.ps1')
Import-Native
[Th]::LoadFonts((Join-Path $script:Root 'assets\fonts'))
Import-Store
foreach ($p in (Get-AppLoadList $script:Root 'app')) { . $p }
$script:App.IniPath = Join-Path $qaDir 'GameUserSettings.ini'
$script:App.FortniteProc = 'QaNoSuchFortniteProcess'
$script:Headless = $true
$script:NoRestoreWatcher = $true
$script:DisplayIO = @{
    Monitors = { @([pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'Fake' }) }
    Modes    = { param($Dev) [pscustomobject]@{ W = 1920; H = 1080; Hz = 60 }; [pscustomobject]@{ W = 1440; H = 1080; Hz = 60 } }
    Current  = { param($Dev) @(1920, 1080, 60) }
    Native   = { param($Dev) @(1920, 1080, 60) }
    Set      = { param($Dev, $W, $H, $Hz, $Fo) 0 }
    Restore  = { param($Dev) 0 }
    Gamma    = { param($Dev, $Bri, $Con, $Gam) $true }
    GammaDistance = { param($Dev) 0 }
}
$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
function Pump([int]$Ms = 0) { [Windows.Forms.Application]::DoEvents(); if ($Ms) { Start-Sleep -Milliseconds $Ms; [Windows.Forms.Application]::DoEvents() } }
# Every text a visible control under $c shows (drawn controls keep theirs in Title / Desc / Sub / Note).
function Get-ShownTexts($c) {
    if (-not $c.Visible) { return }
    foreach ($n in 'Text', 'Title', 'Desc', 'Sub', 'Note', 'Games', 'Reason') { if ($c.PSObject.Properties[$n] -and $c.$n -is [string] -and $c.$n) { $c.$n } }
    foreach ($k in $c.Controls) { Get-ShownTexts $k }
}

try {
    Initialize-ProductSettings
    Initialize-GameProfiles
    Initialize-ShippedPresets '1440x1080'
    $script:Cur = ConvertTo-Profile (@(Get-Presets)[0])
    $script:Store.settings.firstRunDone = $true
    $script:Store.settings.netChoice = 'off'; Sync-NetGate
    Set-AppAccent $script:Store.settings.accent
    Initialize-DeferredSave
    Build-MainWindow
    $u = $script:UI
    Refresh-PresetList
    Sync-UiFromProfile
    $f = $script:Form
    $f.Show(); Pump 100

    Show-Page 'Home'; Pump 20
    T 'no game picked: the default game is not named on Home' (-not @(@(Get-ShownTexts $f) -match 'Fortnite').Count)
    Write-Host 'A player of another game, no plugin: no Fortnite anywhere outside the Plugins block'
    $script:Store.settings.gameProfiles = @(New-GameProfile 'exe:cs2' 'CS2' 'C:\Games\cs2.exe'); $script:Store.settings.games = @('exe:cs2'); $script:Store.settings.activeGame = 'exe:cs2'
    $found = New-Object Collections.Generic.List[string]; $seen = 0
    # not looked at: the list of every known game, the sensitivity converter (Fortnite is one of its games) and the
    # volume mixer (it shows the programs really running on this PC)
    foreach ($page in @($script:AllPages.Keys | Where-Object { @('Games', 'Sensitivity', 'AppVolume') -notcontains $_ })) {
        if (-not (Test-Path ('Function:\' + [string]$script:AllPages[$page]))) { continue }
        Show-Page $page; Pump 20; $seen++
        $pageHost = $script:Pages[(Resolve-PageAlias $page).Page]
        $box = @(); if ($u.PluginCards) { $box = @($u.PluginCap) + @($u.PluginCards.Values | ForEach-Object { $_.Card }) }
        foreach ($c in @($pageHost.Controls)) { if ($box -notcontains $c) { foreach ($t in @(Get-ShownTexts $c)) { if ($t -match 'Fortnite|Epic Games|Epic account|Epic launcher') { $found.Add("$page : $($t -replace '\s+', ' ')") } } } }
    }
    Show-Page 'Home'; Pump 20
    foreach ($t in @(Get-ShownTexts $f)) { if ($t -match 'Fortnite|Epic Games|Epic account') { $found.Add("window : $t") } }
    # What's new says once that Fortnite moved to a plugin
    $found = @($found | Where-Object { $_ -notmatch 'Fortnite is a plugin now|One Fortnite page' })
    foreach ($t in @($found | Select-Object -Unique)) { Write-Host "       $t" }
    T "$seen pages built: no text of Fortnite or Epic" ($seen -gt 15 -and $found.Count -eq 0)
    T 'Home has no rendering mode, no Launch Fortnite, no graphics row' (-not $u.HomeRend -and -not $u.LaunchBtn.Visible -and -not $u.ModGfx.Visible)
    Show-Page 'Game'; Pump 20
    T 'the Fortnite page cannot be opened' ($script:CurrentPage -eq 'Home')

    Write-Host 'Library > Plugins'
    $built = & (Join-Path $script:Root 'tools\Build-Plugin.ps1') -Id 'fortnite' -OutDir (Join-Path $qaDir 'dist')
    (Get-PluginEntry 'fortnite').Sha256 = $built.Sha256
    $env:FC_TEST_ZIP = ''
    $script:PluginIO.Fetch = { param($Url, $Dest, $State) if (-not $env:FC_TEST_ZIP) { throw 'offline' }; [IO.File]::Copy($env:FC_TEST_ZIP, $Dest, $true) }
    $script:Restarts = 0
    function Restart-FastConfig { $script:Restarts++; [pscustomobject]@{ Ok = $false; Message = 'test' } }
    $script:Toasts = New-Object Collections.Generic.List[string]
    function Show-Toast([string]$Text, $Kind = 0) { $script:Toasts.Add($Text) }
    function Wait-PluginUi { $d = [DateTime]::Now.AddSeconds(30); while ($script:PluginJob -and [DateTime]::Now -lt $d) { Pump 50; Step-PluginUi } }
    Show-Page 'Modules'; Sync-ModulesPage; Set-ModulesLayout; Pump 100
    $x = $u.PluginCards['fortnite']
    T 'the Fortnite plugin is offered with Install and Install from file' ($x.Card.Visible -and $x.Main.Text -eq 'Install' -and $x.File.Visible)
    T 'internet off: Install is greyed and the card says why' (-not $x.Main.Enabled -and $x.Status.Text -match 'Install from file')
    $firstCap = @($u.ModCaps.Values | Where-Object { $_.Visible } | Sort-Object Top)[0]
    T 'the block sits above the groups, nothing overlaps' ($x.Card.Bottom -le $firstCap.Top)
    $script:Store.settings.netChoice = 'on'; Sync-NetGate; Sync-PluginBox
    T 'internet on: Install can be clicked' ($x.Main.Enabled)
    Invoke-PluginButton 'fortnite'
    T 'downloading: the button cancels' ($x.Main.Text -eq 'Cancel' -or -not $script:PluginJob)
    Wait-PluginUi
    T 'failed download: clear message on the card, Install again' ($x.Status.Text -match 'Download failed' -and $x.Main.Text -eq 'Install' -and (Get-PluginState 'fortnite') -eq 'none')
    $junk = Join-Path $qaDir 'junk.zip'; [IO.File]::WriteAllText($junk, 'not the plugin')
    Invoke-PluginFromFile 'fortnite' $junk
    T 'wrong file: refused, the card says nothing was installed' ($x.Status.Text -match 'Nothing was installed' -and (Get-PluginState 'fortnite') -eq 'none')
    $script:Headless = $true   # no restart by itself in a test
    Invoke-PluginFromFile 'fortnite' $built.Path
    T 'good file, offline or not: installed, the card asks for a restart' ((Get-PluginState 'fortnite') -eq 'installed' -and $x.Main.Text -eq 'Restart now' -and -not $x.File.Visible)

    Write-Host 'After an update: a wanted plugin that is missing'
    Remove-Item -LiteralPath (Get-PluginFolder 'fortnite') -Recurse -Force
    $script:Headless = $false
    function Test-PluginRestartSafe { return $true }
    $script:Store.settings.netChoice = 'off'; Sync-NetGate
    $script:Toasts.Clear(); Start-PluginAutoInstall
    T 'offline: said once, with where to install from a file' (-not $script:PluginJob -and $script:Toasts.Count -eq 1 -and $script:Toasts[0] -match 'file')
    $script:Store.settings.netChoice = 'on'; Sync-NetGate
    $env:FC_TEST_ZIP = ''; $script:Toasts.Clear(); Start-PluginAutoInstall; Wait-PluginUi
    T 'download fails: said, and tried again later' ($script:PluginNextTry -lt [DateTime]::MaxValue -and @($script:Toasts | Where-Object { $_ -match 'tries again' }).Count -eq 1)
    $env:FC_TEST_ZIP = $built.Path; $script:PluginNextTry = [DateTime]::Now.AddSeconds(-1); Step-PluginUi; Wait-PluginUi
    T 'the next try installs it, says so and restarts' ((Get-PluginState 'fortnite') -eq 'installed' -and @($script:Toasts | Where-Object { $_ -match 'is installed' }).Count -eq 1 -and $script:Restarts -eq 1)
    $script:Headless = $true
    if ($script:PluginTimer) { $script:PluginTimer.Stop() }
} catch {
    T "no error: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptName):$($_.InvocationInfo.ScriptLineNumber)" $false
} finally {
    try { if ($script:Form) { $script:Form.Dispose() } } catch { }
}
Remove-Item -LiteralPath $qaDir -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "plugin window tests: $script:Pass ok, $script:Fail failed"
exit $(if ($script:Fail) { 1 } else { 0 })
