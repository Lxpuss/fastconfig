# Game safety (src\core\Games.ps1, src\app\GameSafety.ps1) and the game list of "My games". Logic only: fake process names,
# no window is ever created, no game or process is started.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\GameSafetyTests.ps1   (exit code 0 = all passed)
$ErrorActionPreference = 'Stop'
$env:TRYHARD_LANG = 'en'
$script:Root = Split-Path $PSScriptRoot -Parent
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-safety-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force (Join-Path $tmp 'data') | Out-Null
$env:TRYHARD_DATA = Join-Path $tmp 'data'
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Macros', 'Storage', 'NetChoice', 'Games', 'Modules') { $p = Join-Path $script:Root "src\core\$f.ps1"; if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $script:Root "src\v2\core\$f.ps1" }; . $p }
. (Join-Path $script:Root 'src\app\FirstRun.ps1')   # functions only (brings Onboarding.ps1 and GameSafety.ps1)
$script:Store = New-DefaultStore
$script:UI = @{}
$script:Headless = $true
$script:Toasts = New-Object Collections.Generic.List[string]
function Show-Toast([string]$Text, [int]$Kind = 0) { $script:Toasts.Add($Text) }
function Show-GameNotice([string]$Text, [switch]$Dialog) { }
$script:Pass = 0; $script:Fail = 0
function T([string]$Name, $Cond) { if ($Cond) { $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green } else { $script:Fail++; Write-Host "  FAIL $Name" -ForegroundColor Red } }

Write-Host '-- My games: the same list as the first run'
$script:FrPending = [ordered]@{}; $script:FrEdit = $true; $script:FrReplay = $false
$e = @(Get-FirstRunEntries); $ids = @($e | ForEach-Object { $_.Id })
$all = @(@($script:GameCatalog) + @($script:GameListedAll) | ForEach-Object { $_.id })
T "every known game can be found by name ($($all.Count)); 'Add a game (.exe)' is a button, not an entry" ($all.Count -ge 16 -and @($all | Where-Object { $ids -notcontains $_ }).Count -eq 0 -and $ids -notcontains 'add' -and $ids.Count -eq $all.Count)
$script:FrSel = New-Object Collections.Generic.List[string]; $script:FrSel.Add('fortnite')
function Get-MatchIds([string]$q) { return (@(Get-GamePickerMatches $q) | ForEach-Object { $_.Id }) -join ',' }
T 'picker search: fort = Fortnite only when it is not picked yet' ((Get-MatchIds 'fort') -eq '' -and (@($script:FrSel.Clear()) -or $true) -and (Get-MatchIds 'fort') -eq 'fortnite')
T 'picker search: valo, cs2 and cs find their game, case and spaces do not matter' ((Get-MatchIds 'VALO') -eq 'valorant' -and (Get-MatchIds 'cs2') -eq 'cs2' -and (Get-MatchIds ' counter ') -eq 'cs2' -and (Get-MatchIds 'rain') -eq 'r6')
T 'picker search: nothing typed = nothing shown; nonsense = nothing' ((Get-MatchIds '') -eq '' -and (Get-MatchIds 'zzzzqq') -eq '')
T 'picker search: at most 5 matches, best first' (@(Get-GamePickerMatches 'a').Count -le 5 -and @(Get-GamePickerMatches 'a').Count -ge 1)
$script:FrSel.Add('valorant'); T 'picker search: a picked game is not offered again' ((Get-MatchIds 'valo') -eq ''); $script:FrSel.Clear()
$script:FrPending['exe:mygame'] = [pscustomobject]@{ Name = 'My Game'; Path = 'C:\x\mygame.exe' }
T 'picker search: a game added by .exe can be found by its name' ((Get-MatchIds 'my g') -eq 'exe:mygame'); $script:FrPending.Clear()
T 'picker marks: Checked / Not checked from the same test as the risk notice' ((Test-SafetyConfirmed 'valorant') -and -not (Test-SafetyConfirmed 'cod'))
$script:FrSel = New-Object Collections.Generic.List[string]
T 'no game picked: the first run goes on with what the app falls back to' ((@(Get-FirstRunEffectiveGames) -join ',') -eq 'fortnite')
$sel = (New-DefaultStore).settings; T 'Complete-GameSelection: empty is refused unless -AllowEmpty (first run, no game)' (-not (Complete-GameSelection @()) -and (Complete-GameSelection @() -AllowEmpty) -and @($script:Store.settings.games).Count -eq 0 -and @(Get-SelectedGameIds)[0] -eq 'fortnite' -and $script:Store.settings.firstRunDone)
T 'listed games have a name and a tint' (@($script:GameListedAll | Where-Object { -not $_.name -or -not ($_.PSObject.Properties.Name -match 'colou?r|tint') }).Count -eq 0)
T 'Settings > My games shows only the games step' ((@(Get-FirstRunSteps) -join ',') -eq 'games')
$script:FrEdit = $false; $script:FrSel = New-Object Collections.Generic.List[string]
T 'first run: Game safety is not a step any more (audit F28: warning at launch + Settings)' (@(Get-FirstRunSteps) -notcontains 'safety')

Write-Host '-- the data file'
$items = @($script:SafetyItems)
$json = ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $script:Root 'src\data\game-safety.json')))
$json = @($json | ForEach-Object { $_ })
T '16 games, each with block and warn' ($json.Count -ge 16 -and @($json | Where-Object { -not $_.PSObject.Properties['block'] -or -not $_.PSObject.Properties['warn'] }).Count -eq 0)
T 'only things FastConfig can switch off are in block' (@($json | ForEach-Object { @($_.block) } | Where-Object { $_ -and $script:SafetyEnforceable -notcontains $_ }).Count -eq 0)
T 'known item names, none in both lists' (@($json | Where-Object { $b = @($_.block); @(@($b) + @($_.warn) | Where-Object { $_ -and $items -notcontains $_ }).Count -or @(@($_.warn) | Where-Object { $_ -and $b -contains $_ }).Count }).Count -eq 0)
T 'stretched and colours are never switched off' (@($json | Where-Object { @($_.block) -contains 'stretched' -or @($_.block) -contains 'colors' }).Count -eq 0)
T 'competitive games: crosshair and overlays off' (@('fortnite', 'valorant', 'cs2', 'apex', 'cod', 'r6', 'overwatch2', 'pubg', 'rocketleague', 'lol', 'marvelrivals', 'thefinals', 'tarkov' | Where-Object { $b = (Get-GameSafety $_).Block; @('crosshair', 'inputOverlay', 'otherOverlays' | Where-Object { $b -notcontains $_ }).Count }).Count -eq 0)
T 'Rust keeps the crosshair, Minecraft and Roblox switch nothing off' ((Get-GameSafety 'rust').Block -notcontains 'crosshair' -and (Get-GameSafety 'minecraft').Block.Count -eq 0 -and (Get-GameSafety 'roblox').Block.Count -eq 0)
T 'a game of the player: nothing blocked, everything warned' ((Get-GameSafety 'exe:foo').Block.Count -eq 0 -and (Get-GameSafety 'exe:foo').Warn.Count -eq $items.Count)

Write-Host '-- detection by process name'
T 'nothing running: nothing blocked' (-not (Update-SafetyState @('explorer', 'chrome')) -and -not (Test-SafetyBlocked 'crosshair'))
T 'Fortnite running (case does not matter)' ((Update-SafetyState @('explorer', 'fortniteclient-win64-shipping')) -and (Test-SafetyBlocked 'crosshair') -and (Test-SafetyBlocked 'inputOverlay') -and (Test-SafetyBlocked 'otherOverlays') -and -not (Test-SafetyBlocked 'quickMenu'))
T 'reason is plain' ((Get-SafetyReason 'crosshair') -eq 'Off while Fortnite is running (Game safety)')
T 'same processes again: no change' (-not (Update-SafetyState @('FortniteClient-Win64-Shipping')))
T 'game closed: released' ((Update-SafetyState @('explorer')) -and -not (Test-SafetyBlocked 'crosshair') -and (Get-SafetySignature) -eq '')
[void](Update-SafetyState @('RustClient'))
T 'Rust: overlays off, crosshair allowed' ((Test-SafetyBlocked 'inputOverlay') -and -not (Test-SafetyBlocked 'crosshair'))
[void](Update-SafetyState @('RustClient', 'cs2'))
T 'two games: the union' ((Test-SafetyBlocked 'crosshair') -and (Test-SafetyBlocked 'inputOverlay'))
T 'unconfirmed process names are not detected' (-not (Test-SafetyDetectable 'thefinals') -and -not (Test-SafetyDetectable 'cod') -and (Test-SafetyDetectable 'fortnite'))
T 'and the player is told so' ((Get-SafetyGameLine 'thefinals') -like "Can't detect it yet*" -and (Get-SafetyGameLine 'thefinals') -match 'may not even start' -and (Get-SafetyGameLine 'fortnite') -like 'Turns off:*')
# only a game whose process name is confirmed is "checked" (risk notice, first run)
T 'confirmed games are checked (flag in the data file + a process name)' ((@('fortnite', 'valorant', 'cs2', 'apex', 'lol', 'marvelrivals', 'rust' | Where-Object { -not (Test-SafetyConfirmed $_) }).Count -eq 0))
T 'games with no confirmed process name are not checked, nor a custom game, nor an unknown id' ((@('cod', 'r6', 'overwatch2', 'pubg', 'rocketleague', 'thefinals', 'tarkov', 'minecraft', 'roblox', 'exe:foo', 'nope' | Where-Object { Test-SafetyConfirmed $_ }).Count -eq 0))
T 'status words: Checked / Not checked, use at your own risk' ((Get-SafetyStatusText 'fortnite') -eq 'Checked while it runs.' -and (Get-SafetyStatusText 'cod') -eq 'Not checked: use at your own risk.' -and (Get-SafetyStatusText 'exe:foo') -like 'Not checked*')
T 'an unconfirmed game is never described as turning things off' ((Get-SafetyGameLine 'cod') -notlike 'Turns off*' -and (Get-SafetyGameLine 'cod') -like "Can't detect it yet*")
$script:SafetyDataPath = Join-Path $tmp 'named-only.json'
[IO.File]::WriteAllText($script:SafetyDataPath, '[{"id":"zzgame","name":"ZZ","processNames":["zz.exe"],"block":["crosshair"],"warn":[]},{"id":"yygame","name":"YY","processNames":["yy.exe"],"confirmed":true,"block":["crosshair"],"warn":[]},{"id":"xxgame","name":"XX","processNames":["xx.exe"],"confirmed":"yes","block":[],"warn":[]}]')
$script:SafetyData = $null
T 'a process name without "confirmed": true is not checked (flag must be the boolean true)' (-not (Test-SafetyConfirmed 'zzgame') -and (Test-SafetyConfirmed 'yygame') -and -not (Test-SafetyConfirmed 'xxgame'))
$script:SafetyDataPath = $null; $script:SafetyData = $null
T 'the first run games step carries the notice and the Why? link' ((Get-Content -LiteralPath (Join-Path $script:Root 'src\app\Onboarding.ps1') -Raw) -match "Use at your own risk: some games" -and (Get-Content -LiteralPath (Join-Path $script:Root 'src\app\Onboarding.ps1') -Raw) -match "Open-SafetyWhy")
$script:SafetyDataPath = Join-Path $tmp 'fake.json'
[IO.File]::WriteAllText($script:SafetyDataPath, '[{"id":"thefinals","name":"THE FINALS","processNames":["QaFakeFinals.exe"],"block":["crosshair","inputOverlay","otherOverlays","quickMenu"],"warn":["boost"]}]')
$script:SafetyData = $null
[void](Update-SafetyState @('QaFakeFinals'))
T 'a fake process name in a test data file works the same' ((Test-SafetyBlocked 'quickMenu') -and (Get-SafetyReason 'quickMenu') -like 'Off while THE FINALS*')
$script:SafetyDataPath = $null; $script:SafetyData = $null

Write-Host '-- switches while a game runs'
[void](Update-SafetyState @('cs2'))
$script:Cur = New-Profile -Name 'T'; $script:Cur.mCross = $false
$r = Set-ModuleActive 'crosshair' $true
T 'switch cannot turn the crosshair on, with the reason' (-not $r.Ok -and $r.Message -like 'Off while Counter-Strike 2*' -and -not $script:Cur.mCross)
T 'module ids map to their item' ((Get-SafetyModuleItem 'overlays') -eq 'inputOverlay' -and (Get-SafetyModuleItem 'decor') -eq 'otherOverlays' -and (Get-SafetyModuleItem 'mic') -eq 'otherOverlays' -and (Get-SafetyModuleItem 'boost') -eq '')
T 'a refused shortcut says why' ((Deny-IfBlocked 'crosshair') -and $script:Toasts[-1] -like 'Off while Counter-Strike 2*' -and -not (Deny-IfBlocked 'quickMenu'))
T 'summary names the game and what is off' ((Get-SafetySummary) -eq 'Game safety: crosshair, on-screen keys, other overlays off while Counter-Strike 2 runs.')

Write-Host '-- the setting'
$script:Asked = New-Object Collections.Generic.List[int]
$script:SafetyAsk = { param([int]$Step) $script:Asked.Add($Step); return ($Step -eq 1) }
T 'off is asked twice; the second No keeps it on' (-not (Set-GameSafety $false) -and ($script:Asked -join ',') -eq '1,2' -and $script:Store.settings.gameSafety)
$script:SafetyAsk = { param([int]$Step) $true }
T 'two Yes turn it off' ((Set-GameSafety $false) -and -not $script:Store.settings.gameSafety)
[void](Update-SafetyState @('cs2'))
T 'off: nothing is blocked' (-not (Test-SafetyBlocked 'crosshair'))
[void](Set-GameSafety $true); [void](Update-SafetyState @('cs2'))
T 'on again at once' ($script:Store.settings.gameSafety -and (Test-SafetyBlocked 'crosshair'))
$script:Asked.Clear()
$script:Fr = @{ Safety = $true }; $script:FrConfirm = { $false }
function Update-FirstRunSafety { }
Select-FirstRunSafety $false
T 'first run: No asks a second time, Keep it on keeps it' ($script:Fr.Safety)
$script:FrConfirm = { $true }; Select-FirstRunSafety $false
T 'first run: confirmed No' (-not $script:Fr.Safety)

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "Game safety: $script:Pass ok, $script:Fail failed"
exit $(if ($script:Fail) { 1 } else { 0 })
