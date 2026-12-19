# Split modules (src\core\SplitModules.ps1): Fortnite graphics parts, colour parts, input overlays, decor kinds. Logic only: no window,
# no game, no screen change. Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\SplitModulesTests.ps1
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
$script:Root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-split-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force (Join-Path $tmp 'data') | Out-Null
$env:TRYHARD_DATA = Join-Path $tmp 'data'
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Startup', 'Storage', 'NetChoice', 'Games', 'Modules', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'Performance', 'Optimize', 'Boost', 'BoostModules', 'SplitModules') { $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p }
$script:Headless = $true
$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }

Write-Host '-- registry'
$gids = @(Get-SplitGroupIds)
T "6 grouped modules ($($gids -join ','))" (($gids -join ',') -eq 'gfx,gfxperf,colours,boostcpu,boostwin,boostnet')
T 'the graphics and colour lines are exactly the preset part ids' (((@(@('gfx', 'gfxperf') | ForEach-Object { (Get-SplitGroup $_).Parts }) | Sort-Object) -join ',') -eq ((@($script:GfxPartIds | Where-Object { $_ -ne 'gfxrenderer' }) | Sort-Object) -join ',') -and (((Get-SplitGroup 'colours').Parts | Sort-Object) -join ',') -eq ((@($script:ColPartIds) | Sort-Object) -join ','))
T 'every graphics quality item is one line of the one Fortnite graphics module' (@('gfxview', 'gfxshadows', 'gfxaa', 'gfxtextures', 'gfxeffects', 'gfxpost', 'gfxfoliage', 'gfxresolution' | Where-Object { (Get-SplitPartGroup $_) -ne 'gfx' }).Count -eq 0)
T 'every PC boost tweak is in exactly one module' (((@(@(Get-SplitGroupIds 'boost') | ForEach-Object { (Get-SplitGroup $_).Parts }) | Sort-Object) -join ',') -eq ((@(Get-BoostModuleIds) | Sort-Object) -join ','))
T 'every preset line says how it is edited' (@(@($script:GfxPartIds | Where-Object { $_ -ne 'gfxrenderer' }) + $script:ColPartIds | Where-Object { -not (Get-SplitModuleDef $_).Edit }).Count -eq 0)
T 'every module has Title, short Desc (64 max), Changes, Back, Risk' (@($gids | Where-Object { $d = Get-SplitGroup $_; -not $d.Title -or -not $d.Desc -or $d.Desc.Length -gt 64 -or -not $d.Changes -or -not $d.Back -or -not $d.Risk }).Count -eq 0)
T 'every module is registered with a Master switch and its own page' (@($gids | Where-Object { $m = Get-Module $_; -not $m -or -not $m.Master -or $m.Page -ne (Get-SplitGroup $_).Page }).Count -eq 0)
T 'no line is a module of its own in the Library' (@(Get-StoreModules | Where-Object { $script:GfxPartIds -contains $_.Id -or $script:ColPartIds -contains $_.Id -or @(Get-BoostModuleIds) -contains $_.Id -or @('overkeys', 'overwasd', 'overmouse', 'overpad', 'decorpics', 'decortext') -contains $_.Id -or $_.Id -eq 'quickswitch' -or $_.Id -eq 'launcherrestart' }).Count -eq 0)

Write-Host '-- graphics parts: only their own ini keys'
$base = New-Profile -Name 'T'
$p = New-Profile -Name 'P1'; $p.mGfx = $true; $p.gq = 1; $p.gView = 1; $p.gShadow = 0; $p.gfps = 144
$all = @(Build-GfxChanges $p)
T 'no list: the same change list as before (not filtered)' ($all.Count -gt 5 -and (Get-GfxPartFilter $p) -eq $null)
$q = New-Profile -Name 'P2' -GfxParts @('gfxview'); $q.mGfx = $true; $q.gq = 1; $q.gView = 1; $q.gShadow = 0; $q.gfps = 144
$cv = @(Build-GfxChanges $q)
T 'gfxview alone: only the view distance key' ($cv.Count -eq 1 -and $cv[0].key -like '*ViewDistance*')
$q2 = New-Profile -Name 'P3' -GfxParts @('gfxfps', 'gfxshadows'); $q2.mGfx = $true; $q2.gq = 1; $q2.gShadow = 0; $q2.gfps = 144
$c2 = @(Build-GfxChanges $q2)
T 'two parts: only their keys (shadow + frame rate)' ($c2.Count -eq 2 -and @($c2 | Where-Object { $_.key -like '*Shadow*' }).Count -eq 1 -and @($c2 | Where-Object { $_.key -like '*FrameRateLimit*' }).Count -eq 1)
$union = @(); foreach ($i in $script:GfxPartIds) { $z = New-Profile -Name 'z' -GfxParts @($i); $z.mGfx = $true; $z.gq = 1; $z.gView = 1; $z.gShadow = 0; $z.gfps = 144; $union += @(Build-GfxChanges $z | ForEach-Object { $_.key }) }
T 'every key of the full list belongs to exactly one part (union of parts = full list)' ((($union | Sort-Object -Unique) -join ',') -eq ((@($all | ForEach-Object { $_.key }) | Sort-Object -Unique) -join ',') -and $union.Count -eq ($union | Select-Object -Unique).Count)
$rt = ConvertTo-Profile ($q | ConvertTo-Json -Depth 6 | ConvertFrom-Json)
T 'the part list survives save / load (ConvertTo-Profile)' ((@($rt.gfxParts) -join ',') -eq 'gfxview')

Write-Host '-- colour parts'
$c = New-Profile -Name 'C1'; $c.bri = 5; $c.con = 130; $c.gam = 120; $c.vib = 70
$v = Get-ColourValues $c
T 'no list: all four values as set' ($v.Bri -eq 5 -and $v.Con -eq 130 -and $v.Gam -eq 120 -and $v.Vib -eq 70)
$c2 = New-Profile -Name 'C2' -ColParts @('colcontrast'); $c2.bri = 5; $c2.con = 130; $c2.gam = 120; $c2.vib = 70
$v2 = Get-ColourValues $c2
T 'contrast only: the others are neutral (0 / 100 / 100 / 0)' ($v2.Bri -eq 0 -and $v2.Con -eq 130 -and $v2.Gam -eq 100 -and $v2.Vib -eq 0)

Write-Host '-- state and hearts'
$script:Store = New-DefaultStore; $script:Store.settings.homeModules = @()
$script:Cur = New-Profile -Name 'W'; $script:Cur.mGfx = $true; $script:Cur.mColors = $true
Set-SplitHeart 'gfx' $false
T 'module not on Home: none of its lines is on, Activate leaves them alone' (-not (Test-SplitPartOn 'gfxview') -and -not (Test-SplitGroupOn 'gfx') -and (@(Get-PresetSplitParts (Get-HeartedProfile $script:Cur) 'gfx') -notcontains 'gfxview'))
Set-SplitHeart 'gfx' $true; Set-SplitHeart 'gfxperf' $true
T 'on Home again: the lines of the preset are on' ((Test-SplitPartOn 'gfxview') -and (Test-SplitGroupOn 'gfx'))
[void](Set-SplitPartOn 'gfxview' $false)
T 'one line off: only that one (the preset keeps its values)' (-not (Test-SplitPartOn 'gfxview') -and (Test-SplitPartOn 'gfxshadows') -and @(Get-SplitPartsOn 'gfx').Count -eq 8)
T 'card / Home value counts the lines' ((Get-SplitValueText 'gfx') -eq '8 of 9')
$hp = Get-HeartedProfile $script:Cur
T 'Activate applies the switched-on lines' ((@(Get-PresetSplitParts $hp 'gfx')) -notcontains 'gfxview' -and $hp.mGfx)
[void](Set-SplitGroupOn 'gfx' $false)
T 'module switch off: every graphics line off, performance untouched' (-not (Test-SplitGroupOn 'gfx') -and (Test-SplitGroupOn 'gfxperf') -and $script:Cur.mGfx)
[void](Set-SplitGroupOn 'gfx' $true)
T 'module switch on: the lines that were on come back, not the one switched off' ((Test-SplitGroupOn 'gfx') -and -not (Test-SplitPartOn 'gfxview') -and @(Get-SplitPartsOn 'gfx').Count -eq 8)

Write-Host '-- migration from 0.9.1 data'
$script:Store = New-DefaultStore
$s = $script:Store.settings; $s.homeModules = @(); $s.modulesVersion = 5
$pre = New-Profile -Name 'Old'; $pre.mGfx = $true; $pre.mColors = $false
$script:Store.presets = @($pre); $script:Store.working = $pre.PSObject.Copy()
Set-ModProp $s 'activateModules' @('crosshair', 'overlays', 'decor')
$snap0 = ($pre | ConvertTo-Json -Depth 6 -Compress)
T 'the migration runs once' (Invoke-GroupModulesMigration 5)
T 'the Activate list keeps crosshair, key display and decor' ((@($s.activateModules) -join ',') -eq 'crosshair,overlays,decor')
T 'presets are untouched (lossless)' (($script:Store.presets[0] | ConvertTo-Json -Depth 6 -Compress) -eq $snap0)
$script:Cur = $script:Store.working
T 'graphics stay on, every line; colours stay off' ((Test-SplitGroupOn 'gfx') -and @(Get-SplitPartsOn 'gfx').Count -eq 9 -and @(Get-SplitPartsOn 'gfxperf').Count -eq 4 -and -not (Test-SplitGroupOn 'colours'))
$j = ($s | ConvertTo-Json -Depth 8 -Compress)
T 'idempotent: a second run changes nothing and returns false' (-not (Invoke-GroupModulesMigration 5) -and (($s | ConvertTo-Json -Depth 8 -Compress) -eq $j))

Write-Host '-- migration from 0.9.2 data (one module per part)'
$script:Store = New-DefaultStore
$s = $script:Store.settings; $s.modulesVersion = 6
$pre = New-Profile -Name 'New' -GfxParts @('gfxview', 'gfxshadows', 'gfxfps'); $pre.mGfx = $true; $pre.mColors = $true
$script:Store.presets = @($pre); $script:Store.working = $pre.PSObject.Copy()
# hearted: view distance and frame rate (not shadows), contrast only, two overlay kinds, pictures
$s.homeModules = @('gfxview', 'gfxfps', 'colcontrast', 'overwasd', 'overmouse', 'decorpics', 'quickswitch')
$s.homeHidden = @('gfxshadows')
Set-ModProp $s 'activateModules' @('overwasd', 'overmouse', 'decortext', 'cpucores', 'fastdns')
$s.presetModules = @([pscustomobject]@{ name = 'New'; ids = @('overpad', 'decorpics', 'power') })
[void](Convert-SplitModuleLists)
T 'it runs' (Invoke-GroupModulesMigration 6)
T 'Home: no old part id is left; decor and the accounts entry are one each' ((@($s.homeModules) -join ',') -eq 'decor,accounts')
T 'a graphics line that was off Home in 0.9.2 does not hide the whole module' (@($s.homeHidden) -notcontains 'gfx')
T 'Activate lists: kinds merged once, PC boost lines kept' ((@($s.activateModules) -join ',') -eq 'overlays,decor,cpucores,fastdns' -and (@($s.presetModules[0].ids) -join ',') -eq 'overlays,decor,power')
$script:Cur = $script:Store.working
T 'what Activate did in 0.9.2 it still does: the hearted lines only' ((@(Get-SplitPartsOn 'gfx') -join ',') -eq 'gfxview' -and (@(Get-SplitPartsOn 'gfxperf') -join ',') -eq 'gfxfps' -and (@(Get-SplitPartsOn 'colours') -join ',') -eq 'colcontrast')
$j = (($script:Store | Select-Object presets, working, settings) | ConvertTo-Json -Depth 8 -Compress)
T 'idempotent from 0.9.2 too' (-not (Convert-SplitModuleLists) -and -not (Invoke-GroupModulesMigration 6) -and ((($script:Store | Select-Object presets, working, settings) | ConvertTo-Json -Depth 8 -Compress) -eq $j))

Write-Host '-- test sandbox: a test can never touch real processes, DNS, power plan, registry (no process is started here)'
T 'sandbox is on in a test run (TRYHARD_DATA set)' ((Test-OptSandboxed) -and (Test-BoostSandboxed))
# a real call on a made-up process / path would THROW; the guard returns quietly instead
$thrown = $false
try { [void](& $script:OptIO.Kill 999999 'NoSuchProcessQa'); [void](& $script:OptIO.CloseWindow 999999 'NoSuchProcessQa'); & $script:OptIO.Start 'C:\NoSuchFolderQa\nothing.exe' '' } catch { $thrown = $true }
T 'real Kill / CloseWindow / Start are refused (a real call on a made-up target would throw)' (-not $thrown)
T 'real CloseWindow answers false, real Processes lists nothing (close-apps finds nothing to close)' (-not (& $script:OptIO.CloseWindow 999999 'x') -and @(& $script:OptIO.Processes).Count -eq 0)
T 'real DNS writes are refused' ((& $script:OptIO.DnsSet 99999 @('1.1.1.1')) -eq $true -and (& $script:OptIO.DnsReset 99999) -eq $true)
T 'real power plan, mouse and service writes are refused' (-not (& $script:BoostIO.PowerApply 'x') -and -not (& $script:BoostIO.PowerSetAc 'a' 'b' 'c' 1) -and -not (& $script:BoostIO.SvcStop 'QaNoSuchService') -and -not (& $script:BoostIO.MouseSet 6 10 1))
& $script:BoostIO.RegWrite 'HKCU:\Software\TryhardSandboxTest' 'v' 1
T 'nothing was written to the real registry' (-not (Test-Path 'HKCU:\Software\TryhardSandboxTest'))
$env:TRYHARD_REAL_DISPLAY = '1'; T 'TRYHARD_REAL_DISPLAY=1 lifts the guard (manual runs only)' (-not (Test-OptSandboxed) -and -not (Test-BoostSandboxed)); Remove-Item Env:\TRYHARD_REAL_DISPLAY
Write-Host ''
Write-Host "split modules tests: $script:Pass passed, $script:Fail failed"
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
exit $(if ($script:Fail) { 1 } else { 0 })
