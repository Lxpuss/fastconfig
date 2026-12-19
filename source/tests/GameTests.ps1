# Games picked on the first-run screen, per-game profiles, one-time migration, detection, launch of other games
# (dot-sourced by Run-Tests.ps1: Check, $tmp, $script:Root exist). Nothing is launched: $script:GamesIO is replaced.
. (Join-Path $script:Root 'src\core\GameProfiles.ps1')
. (Join-Path $script:Root 'src\core\Games.ps1')

Write-Host ''
Write-Host 'Games: first run, per-game profiles' -ForegroundColor Cyan
$gtKeep = $script:Store
$gtIO = $script:GamesIO.Clone()
$script:GameStarts = New-Object Collections.ArrayList
$script:GamesIO.Start = { param($Path) [void]$script:GameStarts.Add($Path) }
$script:GamesIO.Describe = { param($Path) '' }
$gtDir = Join-Path $tmp 'games'; New-Item -ItemType Directory -Force $gtDir | Out-Null
$cs2 = Join-Path $gtDir 'cs2.exe'; [IO.File]::WriteAllBytes($cs2, [byte[]]@())
$odd = Join-Path $gtDir 'MyGame.exe'; [IO.File]::WriteAllBytes($odd, [byte[]]@())
$fnExe = Join-Path $gtDir 'FortniteClient-Win64-Shipping.exe'; [IO.File]::WriteAllBytes($fnExe, [byte[]]@())

# ---- catalog ----
$fn = Get-GameInfo 'fortnite'
Check 'catalog: Fortnite supports stretch, colours, graphics, crosshair, keys, accounts' ($fn.Name -eq 'Fortnite' -and (@($fn.Supports) -join ',') -eq 'stretch,colours,graphics,crosshair,keys,accounts' -and $fn.Exes -contains 'FortniteClient-Win64-Shipping' -and -not $fn.Custom)
Check 'catalog: other games = stretch, colours, crosshair' ((@($script:GameOther.supports) -join ',') -eq 'stretch,colours,crosshair')
Check 'feature text' ((Get-GameFeatureText $fn.Supports) -eq 'Stretch, colours, graphics, crosshair, keys, accounts' -and (Get-GameFeatureText @()) -eq '')
Check 'game ids: catalog and exe:<name> only' ((Test-GameId 'fortnite') -and (Test-GameId 'exe:cs2') -and -not (Test-GameId 'exe:') -and -not (Test-GameId 'exe:a/b') -and -not (Test-GameId 'unknown') -and -not (Test-GameId 'exe:CS2'))
Check 'game path: rooted .exe only' ((ConvertTo-GamePath 'C:\G\x.exe') -eq 'C:\G\x.exe' -and (ConvertTo-GamePath 'x.exe') -eq '' -and (ConvertTo-GamePath 'C:\G\x.bat') -eq '' -and (ConvertTo-GamePath 42) -eq '' -and (ConvertTo-GamePath 'C:\a|b.exe') -eq '')

# ---- settings declared (Merge-Settings drops unknown keys) ----
$d = New-DefaultSettings
Check 'settings: firstRunDone, games, gameProfiles, activeGame, gamesVersion declared' ($d.PSObject.Properties['firstRunDone'] -and $d.firstRunDone -eq $false -and $d.PSObject.Properties['games'] -and $d.PSObject.Properties['gameProfiles'] -and $d.PSObject.Properties['activeGame'] -and $d.gamesVersion -eq 0)

# ---- fresh install: first-run screen pending, Fortnite by default ----
$script:Store = New-DefaultStore
Initialize-GameProfiles
$s = $script:Store.settings
Check 'fresh install: first run not done, Fortnite active, version 1' (-not $s.firstRunDone -and (Get-ActiveGameId) -eq 'fortnite' -and $s.gamesVersion -eq 1 -and (@(Get-SelectedGameIds) -join ',') -eq 'fortnite')
Check 'nothing picked = everything for Fortnite (Game page, graphics, accounts)' ((Test-GamePageWanted) -and (Test-GameFeature 'graphics') -and (Test-GameFeature 'accounts'))

# ---- migration of single-game data (one time, backup, lossless) ----
$script:Store = New-DefaultStore
$p1 = New-Profile -Name 'Tryhard' -Res '1440x1080' -Bri 5 -Con 110 -Gam 100 -Gq 0 -G3d 100 -Gfps 240 -Rend 'es31'
$p2 = New-Profile -Name 'Balanced' -Res '' -Gq 2
$script:Store.presets = @($p1, $p2)
$w = ConvertTo-Profile $p1; $w.mStretch = $true; $w.mColors = $false; $w.mGfx = $true; $w.mScreen = $true
$script:Store.working = $w
$script:Store.settings.lastPreset = 'Tryhard'
Save-Store
$rawBefore = [IO.File]::ReadAllText($script:App.DataFile)
$presetsBefore = ConvertTo-Json -InputObject @($script:Store.presets) -Depth 8 -Compress
$bakFile = Join-Path $script:App.DataDir 'data.before-games.json'
Remove-Item $bakFile -ErrorAction SilentlyContinue
Import-Store    # the app start: Import-Store copies the file before reading it, then the migration runs
Check 'migration: data.json copied as it was (data.before-games.json)' ((Test-Path $bakFile) -and [IO.File]::ReadAllText($bakFile) -eq $rawBefore)
Initialize-GameProfiles
$s = $script:Store.settings
$fp = Find-GameProfile 'fortnite'
Check 'migration: Fortnite profile = last preset + switches of the old setup' ($fp -and $fp.preset -eq 'Tryhard' -and $fp.mStretch -and -not $fp.mColors -and $fp.mGfx)
Check 'migration: existing player keeps Fortnite, no first-run screen, version 1' ($s.firstRunDone -and (@($s.games) -join ',') -eq 'fortnite' -and $s.activeGame -eq 'fortnite' -and $s.gamesVersion -eq 1)
Check 'migration: presets and working setup unchanged' ((ConvertTo-Json -InputObject @($script:Store.presets) -Depth 8 -Compress) -eq $presetsBefore -and $script:Store.working.name -eq 'Tryhard' -and $script:Store.working.mStretch)
$fp.preset = 'Balanced'; Save-Store
Import-Store; Initialize-GameProfiles
Check 'migration runs once: profile kept on the next start, backup not rewritten' ((Find-GameProfile 'fortnite').preset -eq 'Balanced' -and [IO.File]::ReadAllText($bakFile) -eq $rawBefore)
Check 'settings survive save + reload (games, profiles, version)' ($script:Store.settings.gamesVersion -eq 1 -and $script:Store.settings.firstRunDone -and @($script:Store.settings.gameProfiles).Count -ge 1)

# ---- other game from its .exe ----
$r = Add-CustomGame 'cs2.exe'
Check 'other game: relative path refused' (-not $r.Ok)
$r = Add-CustomGame (Join-Path $gtDir 'missing.exe')
Check 'other game: missing file refused' (-not $r.Ok -and $r.Message -eq 'File not found')
$r = Add-CustomGame $fnExe
Check 'other game: the Fortnite .exe gives the Fortnite tile' ($r.Ok -and $r.Id -eq 'fortnite' -and -not (Find-GameProfile 'exe:fortniteclient-win64-shipping'))
$r = Add-CustomGame $cs2
$cp = Find-GameProfile 'exe:cs2'
Check 'other game: added with its known name, path kept, watched for auto-activate' ($r.Ok -and $r.Id -eq 'exe:cs2' -and $cp.name -eq 'Counter-Strike 2' -and $cp.path -eq $cs2 -and (Find-Game 'cs2'))
$r2 = Add-CustomGame $odd
Check 'other game: unknown exe named after its file' ($r2.Ok -and (Find-GameProfile 'exe:mygame').name -eq 'MyGame')
$ci = Get-GameInfo 'exe:cs2'
Check 'other game info: custom, exe cs2, no graphics / keys / accounts' ($ci.Custom -and $ci.Exes -contains 'cs2' -and -not (Test-GameFeature 'graphics' 'exe:cs2') -and -not (Test-GameFeature 'accounts' 'exe:cs2') -and (Test-GameFeature 'crosshair' 'exe:cs2'))

# ---- choice ----
Check 'choice: nothing valid refused' (-not (Complete-GameSelection @('nonsense', 'exe:unknown')))
Check 'choice: Fortnite + Counter-Strike 2 stored, MyGame forgotten' ((Complete-GameSelection @('fortnite', 'EXE:cs2', 'fortnite')) -and (@($script:Store.settings.games) -join ',') -eq 'fortnite,exe:cs2' -and -not (Find-GameProfile 'exe:mygame') -and -not (Find-Game 'MyGame') -and (Find-Game 'cs2'))

# ---- per-game profiles ----
$script:Cur = ConvertTo-Profile (@(Get-Presets) | Where-Object { $_.name -eq 'Balanced' })
$script:Cur.mStretch = $true; $script:Cur.mColors = $true; $script:Cur.mGfx = $true
$script:Store.settings.activeGame = 'fortnite'
$n = Switch-GameProfile 'exe:cs2' $script:Cur
Check 'switch to a new game: same preset, its own switches (all off), active = cs2' ($n -and $n.name -eq 'Balanced' -and -not $n.mStretch -and -not $n.mColors -and -not $n.mGfx -and (Get-ActiveGameId) -eq 'exe:cs2')
Check 'Fortnite state saved when leaving it' ((Find-GameProfile 'fortnite').preset -eq 'Balanced' -and (Find-GameProfile 'fortnite').mColors -and (Find-GameProfile 'fortnite').mGfx)
$n = ConvertTo-Profile (@(Get-Presets) | Where-Object { $_.name -eq 'Tryhard' }); $n.mStretch = $true; $n.mGfx = $true
$back = Switch-GameProfile 'fortnite' $n
Check 'other game keeps its preset, never Fortnite graphics' ((Find-GameProfile 'exe:cs2').preset -eq 'Tryhard' -and (Find-GameProfile 'exe:cs2').mStretch -and -not (Find-GameProfile 'exe:cs2').mGfx)
Check 'back to Fortnite: its own preset and switches' ($back.name -eq 'Balanced' -and $back.mStretch -and $back.mColors -and $back.mGfx -and $back.mScreen -and (Get-ActiveGameId) -eq 'fortnite')
Check 'switch to a game not picked refused' ($null -eq (Switch-GameProfile 'exe:mygame' $back))
$script:Store.presets = @(@($script:Store.presets) | Where-Object { $_.name -ne 'Tryhard' })
$x = Switch-GameProfile 'exe:cs2' $back
Check 'deleted preset: the current one is used' ($x.name -eq 'Balanced' -and $x.mStretch)
[void](Switch-GameProfile 'fortnite' $x)

# ---- detection ----
$script:GameDetect.Was = $null
Check 'detect: no game running' ((Step-GameDetect @('explorer', 'chrome') $false) -eq '')
Check 'detect: cs2 starts -> switch to it' ((Step-GameDetect @('explorer', 'cs2') $false) -eq 'exe:cs2')
Check 'detect: still running -> no second switch (edge only)' ((Step-GameDetect @('cs2') $false) -eq '')
Check 'detect: both running -> the active game wins' ((Find-RunningGameId @('cs2', 'FortniteClient-Win64-Shipping')) -eq 'fortnite')
[void](Step-GameDetect @() $false)
Check 'detect: never while Tryhard mode is on' ((Step-GameDetect @('CS2') $true) -eq '')
[void](Step-GameDetect @() $false)
Check 'detect: the active game starting changes nothing' ((Step-GameDetect @('FortniteClient-Win64-Shipping') $false) -eq '')
Check 'running: by process name, any case' ((Test-GameRunning (Get-GameInfo 'exe:cs2') @('CS2')) -and -not (Test-GameRunning (Get-GameInfo 'exe:cs2') @('cs')))

# ---- launch of other games (stubbed) ----
$l = Start-GameExe (Get-GameInfo 'fortnite') @()
Check 'launch: Fortnite has no .exe here (Epic starts it)' (-not $l.Ok -and $script:GameStarts.Count -eq 0)
$l = Start-GameExe (Get-GameInfo 'exe:cs2') @('cs2')
Check 'launch: already running -> not started again' ($l.Ok -and -not $l.Launched -and $script:GameStarts.Count -eq 0)
$l = Start-GameExe (Get-GameInfo 'exe:cs2') @()
Check 'launch: started from its .exe' ($l.Ok -and $l.Launched -and $script:GameStarts.Count -eq 1 -and $script:GameStarts[0] -eq $cs2 -and $l.Message -eq 'Counter-Strike 2 launched')
(Find-GameProfile 'exe:cs2').path = (Join-Path $gtDir 'gone.exe')
$l = Start-GameExe (Get-GameInfo 'exe:cs2') @()
Check 'launch: .exe moved -> message, nothing started' (-not $l.Ok -and $script:GameStarts.Count -eq 1)

# ---- page gating ----
[void](Complete-GameSelection @('exe:cs2'))
Check 'only an other game: no Game page, no graphics, cs2 active' (-not (Test-GamePageWanted) -and -not (Test-GameFeature 'graphics') -and (Get-ActiveGameId) -eq 'exe:cs2')
[void](Complete-GameSelection @('fortnite'))
Check 'Fortnite again: Game page back, other game forgotten' ((Test-GamePageWanted) -and -not (Find-GameProfile 'exe:cs2') -and -not (Find-Game 'cs2'))

# ---- per-game options (WP5: Game page; Set-GameSetting / Get-GameSetting) ----
$ps = $script:Store.settings
$ps.gameProfiles = @(@($ps.gameProfiles) + (New-GameProfile 'exe:cs2' 'Counter-Strike 2' $cs2)); $ps.games = @('fortnite', 'exe:cs2')
$ps.launchAfter = $true; $ps.launchDelay = 0; $ps.autoDetectGame = $true; $ps.autoRevert = $false
foreach ($n in 'launchAfter', 'launchDelay', 'autoActivate', 'autoRevert') { (Find-GameProfile 'fortnite').$n = $null; (Find-GameProfile 'exe:cs2').$n = $null }
Check 'per game: a profile without its own value follows the global one' ((Get-GameSetting 'exe:cs2' 'launchAfter') -eq $true -and (Get-GameSetting 'fortnite' 'launchDelay') -eq 0)
Check 'per game: unknown setting or unknown game refused' (-not (Set-GameSetting 'fortnite' 'nonsense' 1) -and -not (Set-GameSetting 'nogame' 'launchAfter' $true))
Check 'per game: launch off for Fortnite only (Counter-Strike 2 keeps its launch)' ((Set-GameSetting 'fortnite' 'launchAfter' $false) -and (Get-GameSetting 'fortnite' 'launchAfter') -eq $false -and (Get-GameSetting 'exe:cs2' 'launchAfter') -eq $true)
Check 'per game: the old global key no longer follows Fortnite (readers are switched over)' ($ps.launchAfter -eq $true -and (Get-GameSetting 'exe:cs2' 'launchAfter') -eq $true)
Check 'per game: delay is clamped to 0..30 and stays with its game' ((Set-GameSetting 'exe:cs2' 'launchDelay' 99) -and (Get-GameSetting 'exe:cs2' 'launchDelay') -eq 30 -and (Get-GameSetting 'fortnite' 'launchDelay') -eq 0 -and $ps.launchDelay -eq 0)
Check 'per game: auto options are read per game' ((Set-GameSetting 'exe:cs2' 'autoActivate' $false) -and (Set-GameSetting 'exe:cs2' 'autoRevert' $true) -and -not (Get-GameAutoOptions 'exe:cs2').Activate -and (Get-GameAutoOptions 'exe:cs2').Revert -and (Get-GameAutoOptions 'fortnite').Activate -and -not (Get-GameAutoOptions 'fortnite').Revert)
Check 'per game: no Epic account for a game without accounts, none saved yet for Fortnite' ((Get-GameLaunchAccountId 'exe:cs2') -eq '' -and (Get-GameLaunchAccountId 'fortnite') -eq '')
Check 'per game: values survive a profile list clean-up' ((@(ConvertTo-GameProfileList $ps.gameProfiles | Where-Object { $_.id -eq 'exe:cs2' })[0].launchDelay) -eq 30)
# key presets: the shared file is the key file only, never a login; no function exports an account
$kf = Join-Path $gtDir 'ClientSettings.Sav'; [IO.File]::WriteAllBytes($kf, [byte[]](1..255 + 1..255 + 1..255 + 1..255 + 1..16)); $oldKeys = $env:TRYHARD_KEYS_FILE; $env:TRYHARD_KEYS_FILE = $kf
try {
    $sv = Save-KeyPreset 'WP5 test'; $kid = (Get-KeyPresets | Where-Object { $_.name -eq 'WP5 test' } | Select-Object -First 1).id
    $xp = Join-Path $gtDir 'wp5.fckeys'; $ex = Export-KeyPreset $kid $xp
    $bytes = [IO.File]::ReadAllBytes($xp); $txt = [Text.Encoding]::ASCII.GetString($bytes)
    Check 'key preset export: magic + the key file, nothing else' ($sv.Ok -and $ex.Ok -and $bytes.Length -eq (8 + (Get-Item $kf).Length) -and $txt -notmatch 'rememberData|offlineData|RememberMe')
    Remove-KeyPreset $kid
} finally { $env:TRYHARD_KEYS_FILE = $oldKeys }
Check 'accounts: saved logins have no export function' (-not (Get-Command -Name 'Export-*Account*' -ErrorAction SilentlyContinue) -and -not (Get-Command -Name 'Export-Epic*' -ErrorAction SilentlyContinue))

# ---- reading junk ----
$junk = @('x', 42, $null, [pscustomobject]@{ id = 'FORTNITE'; preset = ('p' * 99); mStretch = 'yes'; mGfx = $true }, [pscustomobject]@{ id = 'fortnite' },
    [pscustomobject]@{ id = 'exe:a'; path = 'rel.exe'; name = "bad`nname"; mGfx = $true }, [pscustomobject]@{ id = 'exe:b' }, [pscustomobject]@{ id = 'exe:c' }, [pscustomobject]@{ id = 'exe:d' }, [pscustomobject]@{ id = 'exe:e' }, [pscustomobject]@{ id = '../x' })
$gl = @(ConvertTo-GameProfileList $junk)
Check "profiles from junk: valid ones, no duplicates, 4 other games at most ($($gl.Count))" ($gl.Count -eq 5 -and $gl[0].id -eq 'fortnite' -and $gl[0].preset.Length -eq 40 -and -not $gl[0].mStretch -and $gl[0].mGfx -and $gl[1].path -eq '' -and $gl[1].name -eq 'badname' -and -not $gl[1].mGfx)
Check 'game list from junk' ((@(ConvertTo-GameIdList @('Fortnite', 3, 'fortnite', 'exe:x', 'nope')) -join ',') -eq 'fortnite,exe:x')

$script:GamesIO = $gtIO
$script:Store = $gtKeep
