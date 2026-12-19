# Plugins: the base app without the Fortnite plugin, install from a matching / tampered / hostile zip, the download (faked
# with a local file), remove (Fortnite's file restored first) and the migration of an older setup. Fake display, fake
# settings file, temp data and plugin folders: nothing real is read or written, no request leaves.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\PluginTests.ps1   (exit code 0 = all passed)
param([string]$Phase = '', [string]$Tmp = '')
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
$script:Root = Split-Path $PSScriptRoot -Parent
if (-not $Tmp) { $Tmp = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-plugins-' + [guid]::NewGuid().ToString('N').Substring(0, 8)) }
New-Item -ItemType Directory -Force (Join-Path $Tmp 'data') | Out-Null
$env:TRYHARD_DATA = Join-Path $Tmp 'data'
$env:TRYHARD_PLUGINS = Join-Path $Tmp 'plugins'
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Macros', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib') { . (Join-Path $script:Root "src\core\$f.ps1") }
$script:App.IniPath = Join-Path $Tmp 'GameUserSettings.ini'
$script:App.FortniteProc = 'QaNoSuchFortniteProcess'
$script:NoRestoreWatcher = $true
$script:GameSettleMs = 0
$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }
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
$sec = '[/Script/FortniteGame.FortGameUserSettings]'
$ini = (@($sec, 'FullscreenMode=0', 'ResolutionSizeX=1920', 'ResolutionSizeY=1080', 'FrameRateLimit=0.000000', 'bUseVSync=False', '[ScalabilityGroups]', 'sg.ResolutionQuality=100.000000', 'sg.ShadowQuality=3', 'sg.ViewDistanceQuality=3') -join "`r`n") + "`r`n"
function Get-Ini([string]$Key) { Get-IniAnyValue (Read-IniLines $script:App.IniPath) $Key }
function New-GfxPreset { $p = New-Profile -Name 'Gfx'; $p.mScreen = $false; $p.mGfx = $true; $p.gfps = 144; return $p }

# ---------- phase 'remove': its own process, with the plugin loaded ----------
if ($Phase -eq 'remove') {
    $script:Store = New-DefaultStore
    [IO.File]::WriteAllText($script:App.IniPath, $ini, (New-Object Text.UTF8Encoding $false))
    T 'plugin installed: it is loaded' ((Test-FortnitePart) -and (Get-Command Get-Accounts).ScriptBlock.File -like "$env:TRYHARD_PLUGINS*" -and (Get-GameInfo 'fortnite').Supports -contains 'graphics')
    Add-PluginWanted 'fortnite'
    $r = Invoke-Activate (New-GfxPreset) $false
    T 'plugin installed: Activate writes Fortnite''s file' ($r.Ok -and (Get-Ini 'FrameRateLimit') -like '144*' -and $script:Store.snapshot)
    $script:App.FortniteProc = 'powershell'   # "Fortnite is running"
    $u = Uninstall-Plugin 'fortnite'
    T 'remove while Fortnite runs: refused, plugin and snapshot kept' (-not $u.Ok -and (Get-PluginState 'fortnite') -eq 'installed' -and $script:Store.snapshot)
    $script:App.FortniteProc = 'QaNoSuchFortniteProcess'
    $u = Uninstall-Plugin 'fortnite'
    T 'remove: Fortnite''s file restored first, then the folder goes' ($u.Ok -and (Get-Ini 'FrameRateLimit') -like '0*' -and -not $script:Store.snapshot -and -not (Test-Path -LiteralPath (Get-PluginFolder 'fortnite')))
    T 'remove: no longer wanted (not reinstalled at the next start)' (@(Get-PluginsWanted) -notcontains 'fortnite' -and @(Get-PluginsMissing).Count -eq 0)
    Write-Host "phase: $script:Pass ok, $script:Fail failed"
    exit $(if ($script:Fail) { 1 } else { 0 })
}

[IO.File]::WriteAllText($script:App.IniPath, $ini, (New-Object Text.UTF8Encoding $false))
$script:Store = New-DefaultStore

Write-Host 'Base app without the plugin'
T 'no plugin: none of its code is loaded' (-not (Test-FortnitePart) -and -not (Get-Command Switch-EpicAccount -ErrorAction SilentlyContinue) -and -not (Get-Command Build-GfxChanges -ErrorAction SilentlyContinue) -and -not (Get-Command Read-FortniteKeyBindings -ErrorAction SilentlyContinue))
$g = Get-GameInfo 'fortnite'
T 'no plugin: Fortnite has no graphics, keys or accounts, only the generic parts' ($g.Supports -notcontains 'graphics' -and $g.Supports -notcontains 'keys' -and $g.Supports -notcontains 'accounts' -and $g.Supports -contains 'stretch')
T 'no plugin: the Library offers no Fortnite module' (-not @(Get-StoreModules | Where-Object { @($_.Needs) -contains 'graphics' -or @($_.Needs) -contains 'keys' -or @($_.Needs) -contains 'accounts' }).Count)
$r = Invoke-Activate (New-GfxPreset) $false
T 'no plugin: Activate never writes Fortnite''s file' ($r.Ok -and (Get-Ini 'FrameRateLimit') -like '0*' -and -not $script:Store.snapshot)
[void](Invoke-Deactivate @{})
T 'no plugin: a preset keeps its saved graphics choice' (Test-GameKeepsGfx 'fortnite')

Write-Host 'Recovery without the plugin'
# what a crash leaves behind: Fortnite's file changed, the original values in the store
[IO.File]::WriteAllText($script:App.IniPath, $ini.Replace('FrameRateLimit=0.000000', 'FrameRateLimit=144.000000'), (New-Object Text.UTF8Encoding $false))
$script:Store.snapshot = @([pscustomobject]@{ section = $sec.Trim('[', ']'); key = 'FrameRateLimit'; value = '0.000000' })
$script:Store.state.active = $true
[void](Invoke-Deactivate @{})
T 'Back to normal restores Fortnite''s file with no plugin' ((Get-Ini 'FrameRateLimit') -like '0*' -and -not $script:Store.snapshot)

Write-Host 'Install from a file'
$dist = Join-Path $Tmp 'dist'
$built = & (Join-Path $script:Root 'tools\Build-Plugin.ps1') -Id 'fortnite' -OutDir $dist
$again = & (Join-Path $script:Root 'tools\Build-Plugin.ps1') -Id 'fortnite' -OutDir (Join-Path $Tmp 'dist2')
T 'the zip is reproducible (same sources, same SHA-256)' ($built.Sha256 -eq $again.Sha256)
$entry = Get-PluginEntry 'fortnite'
T 'source tree: no fingerprint, nothing installs' (-not (Install-PluginZip 'fortnite' $built.Path).Ok)
$entry.Sha256 = $built.Sha256
T 'the pinned address is the plugin repository''s release asset' ($entry.Url -ceq "https://github.com/Lxpuss/fastconfig-plugins/releases/download/v$($built.Version)/fortnite-$($built.Version).zip")

$bytes = [IO.File]::ReadAllBytes($built.Path); $bytes[$bytes.Length - 30] = $bytes[$bytes.Length - 30] -bxor 1
$bad = Join-Path $Tmp 'tampered.zip'; [IO.File]::WriteAllBytes($bad, $bytes)
$r = Install-PluginZip 'fortnite' $bad
T 'tampered zip: refused, nothing written' (-not $r.Ok -and (Get-PluginState 'fortnite') -eq 'none' -and @(Get-ChildItem -LiteralPath $env:TRYHARD_PLUGINS -Force -ErrorAction SilentlyContinue).Count -eq 0 -and @(Get-PluginsWanted).Count -eq 0)

Add-Type -AssemblyName System.IO.Compression
function New-Zip([string]$Path, [string]$Name) {
    $fs = [IO.File]::Create($Path); $z = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
    $s = $z.CreateEntry($Name).Open(); $b = [Text.Encoding]::ASCII.GetBytes('x'); $s.Write($b, 0, 1); $s.Dispose(); $z.Dispose(); $fs.Dispose()
}
foreach ($name in '..\evil.ps1', '../../evil.ps1', 'C:\evil.ps1', 'core/evil.exe') {
    $h = Join-Path $Tmp 'hostile.zip'; New-Zip $h $name
    $entry.Sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $h).Hash
    $r = Install-PluginZip 'fortnite' $h
    T "hostile entry '$name' refused even with a matching fingerprint" (-not $r.Ok -and (Get-PluginState 'fortnite') -eq 'none' -and -not (Test-Path -LiteralPath (Join-Path $Tmp 'evil.ps1')) -and -not (Test-Path -LiteralPath (Join-Path $env:TRYHARD_PLUGINS 'evil.ps1')))
}
$entry.Sha256 = $built.Sha256

Write-Host 'Download (faked with a local file)'
$env:FC_TEST_ZIP = $built.Path; $env:FC_TEST_URL = Join-Path $Tmp 'url.txt'
$script:PluginIO.Fetch = { param($Url, $Dest, $State) [IO.File]::WriteAllText($env:FC_TEST_URL, $Url); if (-not $env:FC_TEST_ZIP) { throw 'offline' }; [IO.File]::Copy($env:FC_TEST_ZIP, $Dest, $true) }
function Wait-Download { $d = [DateTime]::Now.AddSeconds(30); do { $x = Step-PluginDownload; if ($x) { return $x }; Start-Sleep -Milliseconds 50 } while ([DateTime]::Now -lt $d); return $null }
$script:Store.settings.netChoice = 'off'
$r = Start-PluginDownload 'fortnite'
T 'internet off: no download starts, the message points to Install from file' (-not $r.Ok -and $r.Message -match 'Install from file' -and -not (Test-Path -LiteralPath $env:FC_TEST_URL))
$script:Store.settings.netChoice = 'on'
$env:FC_TEST_ZIP = ''
[void](Start-PluginDownload 'fortnite'); $x = Wait-Download
T 'download fails: clear message, nothing installed' ($x -and -not $x.Ok -and $x.Message -and (Get-PluginState 'fortnite') -eq 'none')
$env:FC_TEST_ZIP = $bad
[void](Start-PluginDownload 'fortnite'); $x = Wait-Download
T 'a downloaded file that does not match is refused' ($x -and -not $x.Ok -and (Get-PluginState 'fortnite') -eq 'none')
$env:FC_TEST_ZIP = $built.Path
[void](Start-PluginDownload 'fortnite'); $x = Wait-Download
T 'matching download: installed, from the pinned address, remembered' ($x -and $x.Ok -and (Get-PluginState 'fortnite') -eq 'installed' -and [IO.File]::ReadAllText($env:FC_TEST_URL) -ceq $entry.Url -and @(Get-PluginsWanted) -contains 'fortnite')
T 'installed files are those of plugin.json' (@(Get-PluginLoadList 'core').Count -ge 5 -and @(Get-PluginLoadList 'app').Count -ge 3 -and -not @(@(Get-PluginLoadList 'core') + @(Get-PluginLoadList 'app') | Where-Object { -not (Test-Path -LiteralPath $_) }).Count)

Write-Host 'After an app update'
$entry.Version = '99.0.0'
T 'another version on disk: not loaded, to be fetched again' ((Get-PluginState 'fortnite') -eq 'stale' -and -not @(Get-PluginLoadList 'core').Count -and @(Get-PluginsMissing) -contains 'fortnite')
$entry.Version = $built.Version

Write-Host 'Remove (second process, plugin loaded)'
$o = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -Phase remove -Tmp $Tmp 2>&1 | ForEach-Object { [string]$_ })
$code = $LASTEXITCODE
foreach ($l in $o) { Write-Host $l; if ($l -match '^\s+ok ') { $script:Pass++ } elseif ($l -match '^\s+FAIL ') { $script:Fail++ } }
T 'remove process ended cleanly' ($code -eq 0)

Write-Host 'Migration of an older setup'
function Reset-Choice([bool]$Done, [string[]]$Games) {
    $script:Store = New-DefaultStore; $script:Store.settings.firstRunDone = $Done; $script:Store.games = $null
    $script:Store.settings.games = @($Games)
}
Reset-Choice $true @('fortnite'); Initialize-PluginChoices
T 'Fortnite user from before plugins: the plugin is wanted (and missing)' (@(Get-PluginsMissing) -contains 'fortnite' -and $script:Store.settings.pluginsMigrated)
Remove-PluginWanted 'fortnite'; Initialize-PluginChoices
T 'migration runs once: a later removal stays' (@(Get-PluginsWanted) -notcontains 'fortnite')
Reset-Choice $false @(); Initialize-PluginChoices
T 'new install: nothing is wanted before the first run asks' (-not @(Get-PluginsWanted).Count)
Reset-Choice $true @('exe:cs2'); $script:Store.settings.gameProfiles = @(New-GameProfile 'exe:cs2' 'CS2' 'C:\Games\cs2.exe'); Initialize-PluginChoices
T 'a player without Fortnite gets no plugin' (-not @(Get-PluginsWanted).Count)
Reset-Choice $true @('exe:cs2'); [void][IO.Directory]::CreateDirectory((Join-Path $script:App.DataDir 'keypresets')); [IO.File]::WriteAllText((Join-Path $script:App.DataDir 'keypresets\a.sav'), 'x'); Initialize-PluginChoices
T 'saved key presets count as Fortnite use, and stay on disk' (@(Get-PluginsWanted) -contains 'fortnite' -and (Test-Path -LiteralPath (Join-Path $script:App.DataDir 'keypresets\a.sav')))
$m = Merge-Settings ([pscustomobject]@{ plugins = @('fortnite', '..\x', 5); pluginsMigrated = $true })
T 'saved settings keep the plugin choice, junk dropped' (@($m.plugins).Count -eq 1 -and $m.plugins[0] -eq 'fortnite' -and $m.pluginsMigrated)

Remove-Item -LiteralPath $Tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "plugin tests: $script:Pass ok, $script:Fail failed"
exit $(if ($script:Fail) { 1 } else { 0 })
