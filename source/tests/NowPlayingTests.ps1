# Now playing module (src\core\NowPlaying.ps1, src\ui\NowPlayingOverlay.cs, src\app\NowPlayingPage.ps1).
# Dot-sourced by Run-Tests.ps1 after ModuleTests.ps1 (Check, $tmp, Backup / Modules loaded). Model, show rules and backup run in
# this process; the reader, the drawing, the window, the service and the hotkeys run in a separate STA process: the card window
# is only ever placed on a fake working area far off screen, no hotkey is registered, the music is only ever read.
Write-Host "Now playing: model, show rules, backup" -ForegroundColor Cyan

# ---------- model: hostile data is rebuilt and clamped ----------
$d = ConvertTo-NowPlayingConfig $null
Check 'defaults: off, simple level, card, night colours, change mode 8 s, hide when paused' (-not $d.on -and -not $d.advanced -and $d.layout -eq 'card' -and $d.theme -eq 'night' -and $d.mode -eq 'change' -and $d.seconds -eq 8 -and $d.hidePaused -and $d.bg -eq '#121216')
$hostile = [pscustomobject]@{
    on = 'true'; layout = 'ROCKET'; theme = 'x'; scale = 9999; anchor = 'middle'; offX = -50; offY = 1e9; x = 'abc'; y = 5000
    bg = 'red'; text = '#abcdef'; sub = '#12'; accent = 7; mode = 'sometimes'; seconds = 0; games = @('fortnite', '..\..\evil', 'exe:game.exe', 'exe:' + ('x' * 90), 'fortnite', 42)
    font = 'Evil;Font{}'; radius = 99; opacity = 1; bgStyle = 'blur'; bgAlpha = 0; width = 40; artSize = 5; progStyle = 'wave'; progH = 99
    el = [pscustomobject]@{ title = [pscustomobject]@{ color = 'blue'; size = 500; dx = -500; dy = 500 }; art = 'x' }; enter = 'explode'; exit = $null; animMs = 5; scroll = 'yes'; scrollSpeed = 1e6
}
$h = ConvertTo-NowPlayingConfig $hostile
Check 'hostile: layout / theme / anchor / choices fall back to the defaults' ($h.layout -eq 'card' -and $h.theme -eq 'night' -and $h.anchor -eq 'tc' -and $h.mode -eq 'change' -and $h.bgStyle -eq 'solid' -and $h.progStyle -eq 'knob' -and $h.enter -eq 'fade' -and $h.exit -eq 'fade' -and $h.scroll -eq 'auto')
Check 'hostile: numbers clamped (scale 200, offsets 0..400, x default, y 1000, seconds 2, radius 40, opacity 20, bgAlpha 10, width 160, artSize 24, progH 14, anim 100, speed 120)' ($h.scale -eq 200 -and $h.offX -eq 0 -and $h.offY -eq 400 -and $h.x -eq 500 -and $h.y -eq 1000 -and $h.seconds -eq 2 -and $h.radius -eq 40 -and $h.opacity -eq 20 -and $h.bgAlpha -eq 10 -and $h.width -eq 160 -and $h.artSize -eq 24 -and $h.progH -eq 14 -and $h.animMs -eq 100 -and $h.scrollSpeed -eq 120)
Check 'hostile: colours must be #RRGGBB, text colour kept upper-case, the rest default' ($h.bg -eq '#121216' -and $h.text -eq '#ABCDEF' -and $h.sub -eq '#AAACB6' -and $h.accent -eq '#FFFFFF')
Check "hostile: font name safe, 'on' = true / false only, game ids only fortnite / exe:<name> without duplicates ($($h.games -join ','))" ($h.font -eq 'Inter' -and $h.on -eq $true -and (ConvertTo-NowPlayingConfig ([pscustomobject]@{ on = 1 })).on -eq $false -and (@($h.games) -join ',') -eq 'fortnite,exe:game.exe')
Check 'hostile: element colours / sizes / offsets clamped, a non-object element becomes empty' ($h.el.title.color -eq '' -and $h.el.title.size -eq 48 -and $h.el.title.dx -eq -80 -and $h.el.title.dy -eq 80 -and $h.el.art.dx -eq 0 -and $h.el.time.size -eq 0)
Check 'not an object: defaults' ((ConvertTo-NowPlayingConfig 'x').layout -eq 'card' -and (ConvertTo-NowPlayingConfig 42).scale -eq 100 -and (ConvertTo-NowPlayingConfig @(1, 2)).seconds -eq 8)
$many = ConvertTo-NowPlayingConfig ([pscustomobject]@{ games = @(1..30 | ForEach-Object { "exe:g$_.exe" }) })
Check "at most $($script:NpMaxGames) games ($(@($many.games).Count))" (@($many.games).Count -eq $script:NpMaxGames)
$c1 = ConvertTo-NowPlayingConfig ([pscustomobject]@{ layout = 'poster'; scale = 150; font = 'Segoe UI'; games = @('fortnite'); el = [pscustomobject]@{ album = [pscustomobject]@{ color = '#ff0000'; size = 11; dx = 3; dy = -4 } } })
$c2 = ConvertTo-NowPlayingConfig (ConvertFrom-Json (ConvertTo-Json $c1 -Depth 8 -Compress))
Check 'round trip through JSON: identical' ((ConvertTo-Json $c1 -Depth 8 -Compress) -eq (ConvertTo-Json $c2 -Depth 8 -Compress) -and $c2.el.album.color -eq '#FF0000' -and $c2.layout -eq 'poster')
$c3 = ConvertTo-NowPlayingConfig @{ layout = 'banner'; scale = 120 }
Check 'a hashtable is read too' ($c3.layout -eq 'banner' -and $c3.scale -eq 120)

# ---------- presets ----------
$p = ConvertTo-NowPlayingConfig $null
Check 'layout preset minimal: no cover, no album, flat (no background), crisp text edge, thin line' ((Set-NowPlayingLayout $p 'minimal') -and -not $p.showArt -and -not $p.showAlbum -and $p.bgStyle -eq 'none' -and $p.edge -ge 1 -and $p.progStyle -eq 'line')
[void](Set-NowPlayingLayout $p 'banner')
Check 'layout preset banner: cover, album, time, solid again' ($p.showArt -and $p.showAlbum -and $p.showTime -and $p.bgStyle -eq 'solid' -and $p.layout -eq 'banner')
Check 'unknown layout / theme refused' (-not (Set-NowPlayingLayout $p 'x') -and -not (Set-NowPlayingTheme $p 'x') -and $p.layout -eq 'banner')
$p.el.title.color = '#FF0000'
Check 'theme paper: colours, element colours back to the theme' ((Set-NowPlayingTheme $p 'paper') -and $p.theme -eq 'paper' -and $p.bg -eq '#F4F4F6' -and $p.text -eq '#16161A' -and $p.el.title.color -eq '')
[void](Set-NowPlayingTheme $p 'clear')
Check 'theme clear: no background, text edge' ($p.bgStyle -eq 'none' -and $p.edge -eq 1)
$ok = $true; foreach ($t in $script:NpThemes.Keys) { $q = ConvertTo-NowPlayingConfig $null; [void](Set-NowPlayingTheme $q $t); $z = ConvertTo-NowPlayingConfig $q; if ((ConvertTo-Json $q -Depth 8 -Compress) -ne (ConvertTo-Json $z -Depth 8 -Compress)) { $ok = $false } }
Check 'every theme is a valid config' $ok

# ---------- show rules (clock and game are passed in) ----------
$cfg = ConvertTo-NowPlayingConfig @{ on = $true; mode = 'change'; seconds = 5 }
$st = New-NpState; $t0 = [long]100000000000
function New-FakeInfo([string]$Title = 'Song', [string]$Status = 'Playing', [bool]$Avail = $true) { [pscustomobject]@{ Available = $Avail; HasTrack = [bool]$Title; Key = "$Title|Artist|App"; Title = $Title; Artist = 'Artist'; Album = ''; App = 'Spotify.exe'; Status = $Status; Error = '' } }
[void](Step-NpState $st $cfg (New-FakeInfo) $t0)
Check 'change mode: a new track opens a 5 s window' ((Get-NpWantShown $cfg (New-FakeInfo) $st $false '' ($t0 + 40000000)) -and -not (Get-NpWantShown $cfg (New-FakeInfo) $st $false '' ($t0 + 51000000)))
[void](Step-NpState $st $cfg (New-FakeInfo) ($t0 + 60000000))
Check 'same track again: the window is not reopened' (-not (Get-NpWantShown $cfg (New-FakeInfo) $st $false '' ($t0 + 61000000)))
[void](Step-NpState $st $cfg (New-FakeInfo 'Other') ($t0 + 70000000))
Check 'next track reopens it' (Get-NpWantShown $cfg (New-FakeInfo 'Other') $st $false '' ($t0 + 71000000))
[void](Step-NpState $st $cfg (New-FakeInfo 'Other' 'Paused') ($t0 + 200000000))
Check 'paused: hidden (hide when paused)' (-not (Get-NpWantShown $cfg (New-FakeInfo 'Other' 'Paused') $st $false '' ($t0 + 200000001)))
[void](Step-NpState $st $cfg (New-FakeInfo 'Other' 'Playing') ($t0 + 300000000))
Check 'playing again after a pause: shown again for the window' (Get-NpWantShown $cfg (New-FakeInfo 'Other') $st $false '' ($t0 + 301000000))
$cfg2 = ConvertTo-NowPlayingConfig @{ on = $true; mode = 'always'; hidePaused = $false }
$st2 = New-NpState; [void](Step-NpState $st2 $cfg2 (New-FakeInfo) $t0)
Check 'always mode: shown long after the change' ((Get-NpWantShown $cfg2 (New-FakeInfo) $st2 $false '' ($t0 + 9000000000)) -and (Get-NpWantShown $cfg2 (New-FakeInfo 'Song' 'Playing') $st2 $false '' $t0))
Check 'nothing playing / API unavailable / module off: never shown' (-not (Get-NpWantShown $cfg2 (New-FakeInfo '') $st2 $false '' $t0) -and -not (Get-NpWantShown $cfg2 (New-FakeInfo 'Song' 'Playing' $false) $st2 $false '' $t0) -and -not (Get-NpWantShown (ConvertTo-NowPlayingConfig @{ on = $false }) (New-FakeInfo) $st2 $false '' $t0))
$sh = Switch-NpState $st2 $cfg2 $true $t0
Check 'hotkey in always mode: shown -> hidden until the next track, hidden -> shown' (-not $sh -and -not (Get-NpWantShown $cfg2 (New-FakeInfo) $st2 $false '' $t0) -and (Switch-NpState $st2 $cfg2 $false $t0) -and (Get-NpWantShown $cfg2 (New-FakeInfo) $st2 $false '' $t0))
[void](Switch-NpState $st2 $cfg2 $true $t0); [void](Step-NpState $st2 $cfg2 (New-FakeInfo 'Brand new') ($t0 + 5))
Check 'a hidden card comes back with the next track' (Get-NpWantShown $cfg2 (New-FakeInfo 'Brand new') $st2 $false '' ($t0 + 6))
$cg = ConvertTo-NowPlayingConfig @{ on = $true; mode = 'always'; onlyPlaying = $true }
Check 'only while playing a game: hidden when no game runs, shown when one does' (-not (Test-NpGameRule $cg $false '') -and (Test-NpGameRule $cg $true ''))
$cg.games = @('fortnite')
Check 'per-game list: only while that game runs (any other game or none = hidden), wins over only-while-playing' ((Test-NpGameRule $cg $true 'fortnite') -and -not (Test-NpGameRule $cg $true 'exe:other.exe') -and -not (Test-NpGameRule $cg $true '') -and (Test-NpGameRule (ConvertTo-NowPlayingConfig @{}) $false ''))
Check 'status line: playing / paused / nothing / API missing' ((Get-NpStatusText (New-FakeInfo)) -eq 'Playing in Spotify: Song - Artist' -and (Get-NpStatusText (New-FakeInfo 'Song' 'Paused')) -like 'Paused*' -and (Get-NpStatusText (New-FakeInfo '')) -like 'No music*' -and (Get-NpStatusText ([pscustomobject]@{ Available = $false; Error = 'Windows media controls are not available on this PC.' })) -like 'Windows media*')

# ---------- v2: no state jumps, 'seconds' only in change mode, colour effects, new settings, lyrics model ----------
$cfg = ConvertTo-NowPlayingConfig @{ on = $true; mode = 'change'; seconds = 5 }
$st = New-NpState; $t0 = [long]100000000000
$gap = [pscustomobject]@{ Available = $false; HasTrack = $false; Key = ''; Title = ''; Status = ''; Error = 'timeout' }
[void](Step-NpState $st $cfg (New-FakeInfo) $t0); $until = $st.Until
[void](Step-NpState $st $cfg $gap ($t0 + 30000000)); [void](Step-NpState $st $cfg (New-FakeInfo) ($t0 + 40000000))
Check 'a missed reading (slow poll) does not reopen the show window' ($st.Until -eq $until)
[void](Step-NpState $st $cfg (New-FakeInfo 'Song' 'Changing') ($t0 + 50000000)); [void](Step-NpState $st $cfg (New-FakeInfo) ($t0 + 60000000))
Check 'a passing status (Changing) is not a resume' ($st.Until -eq $until)
[void](Step-NpState $st $cfg (New-FakeInfo 'Song' 'Paused') ($t0 + 70000000)); [void](Step-NpState $st $cfg (New-FakeInfo) ($t0 + 80000000))
Check 'a real pause then play is a resume' ($st.Until -gt $until)
$u2 = $st.Until
[void](Step-NpState $st $cfg $gap ($t0 + 100000000)); [void](Step-NpState $st $cfg $gap ($t0 + 200000000)); [void](Step-NpState $st $cfg (New-FakeInfo) ($t0 + 210000000))
Check 'gone for more than 8 s (player closed) then back: shown again' ($st.Until -gt $u2)
$ca = ConvertTo-NowPlayingConfig @{ on = $true; mode = 'always'; seconds = 9 }
$sa = New-NpState; [void](Step-NpState $sa $ca (New-FakeInfo) $t0)
Check "'Show for N seconds' belongs to the change mode: always mode never sets a window" ($sa.Until -eq 0 -and (Get-NpWantShown $ca (New-FakeInfo) $sa $false '' ($t0 + 9000000000)) -and (Switch-NpState $sa $ca $false $t0) -and $sa.Until -eq 0)
$fx = ConvertTo-NowPlayingConfig @{ text = 'rainbow'; accent = 'fx:gf:0:4:4:FF8A00,FF2E88:FF8A00,FF2E88'; sub = 'fx:junk'; el = @{ title = @{ color = 'rainbow' }; eq = @{ color = '#00ff00' } } }
Check 'colours take a colour effect (rainbow, gradient); junk falls back; element colours too' ($fx.text -like 'fx:gfs:*' -and $fx.accent -eq 'fx:gf:0:4:4:FF8A00,FF2E88:FF8A00,FF2E88' -and $fx.sub -eq '#AAACB6' -and $fx.el.title.color -like 'fx:*' -and $fx.el.eq.color -eq '#00FF00')
$d2 = ConvertTo-NowPlayingConfig $null
Check 'defaults of the new settings: cover colours on, shared rainbow clock on, bars on, lyrics OFF (opt-in), no idle motion, knob progress' ($d2.coverColors -and $d2.syncFx -and $d2.showEq -and -not $d2.lyrics -and $d2.motion -eq 'none' -and $d2.progStyle -eq 'knob' -and $d2.lyricsLines -eq 3 -and $d2.lyricsFade)
$h2 = ConvertTo-NowPlayingConfig ([pscustomobject]@{ lyrics = 'maybe'; lyricsLines = 99; lyricsOffset = 1e9; motion = 'shake'; motionSpeed = 0; rimColor = 'x'; progStyle = 'wave' })
Check 'hostile new settings: lyrics stays off, numbers clamped, choices default' (-not $h2.lyrics -and $h2.lyricsLines -eq 5 -and $h2.lyricsOffset -eq 3000 -and $h2.motion -eq 'none' -and $h2.motionSpeed -eq 1 -and $h2.rimColor -eq 'soft' -and $h2.progStyle -eq 'knob')
Check 'lyrics look: slide by default, card font, auto alignment, theme colour for the other lines' ($d2.lyricsAnim -eq 'slide' -and $d2.lyricsFont -eq '' -and $d2.lyricsAlign -eq 'auto' -and $d2.lyricsDim -eq '')
$h3 = ConvertTo-NowPlayingConfig ([pscustomobject]@{ lyricsAnim = 'spin'; lyricsFont = 'Evil;{}'; lyricsAlign = 'diagonal'; lyricsDim = 'red' })
Check 'hostile lyrics look: animation slide, unsafe font = Inter, alignment auto, colour cleared' ($h3.lyricsAnim -eq 'slide' -and $h3.lyricsFont -eq 'Inter' -and $h3.lyricsAlign -eq 'auto' -and $h3.lyricsDim -eq '')
$h4 = ConvertTo-NowPlayingConfig ([pscustomobject]@{ lyricsAnim = 'WORDS'; lyricsFont = 'Segoe UI'; lyricsAlign = 'right'; lyricsDim = '#00ff00' })
Check 'lyrics look kept: words, Segoe UI, right, #00FF00' ($h4.lyricsAnim -eq 'words' -and $h4.lyricsFont -eq 'Segoe UI' -and $h4.lyricsAlign -eq 'right' -and $h4.lyricsDim -eq '#00FF00')
$pl = ConvertTo-NowPlayingConfig $null; [void](Set-NowPlayingLayout $pl 'lyrics')
Check 'layout preset lyrics: only the sung lines (no cover / title / progress, no panel, low centre), lyrics on' ($pl.lyrics -and -not $pl.showArt -and -not $pl.showTitle -and -not $pl.showProgress -and $pl.bgStyle -eq 'none' -and $pl.edge -ge 2 -and $pl.anchor -eq 'bc')
[void](Set-NowPlayingLayout $pl 'card')
Check 'back to a card: title and artist show again' ($pl.showTitle -and $pl.showArtist -and $pl.showArt)
Check 'lyrics layout is a valid config' ((ConvertTo-Json (ConvertTo-NowPlayingConfig $pl) -Depth 8 -Compress) -eq (ConvertTo-Json (ConvertTo-NowPlayingConfig (ConvertTo-NowPlayingConfig $pl)) -Depth 8 -Compress))

# ---------- idle: the card only exists while a track really plays ----------
$ci = ConvertTo-NowPlayingConfig @{ on = $true; mode = 'always'; hidePaused = $false }
$si = New-NpState; $n0 = [long]500000000000
[void](Step-NpState $si $ci (New-FakeInfo) $n0)
Check 'idle: playing = shown' (Get-NpWantShown $ci (New-FakeInfo) $si $false '' ($n0 + 1))
[void](Step-NpState $si $ci (New-FakeInfo 'Song' 'Paused') ($n0 + 10000000))
Check 'idle: paused for a moment (grace 8 s, hide-when-paused off) = still shown' (Get-NpWantShown $ci (New-FakeInfo 'Song' 'Paused') $si $false '' ($n0 + 50000000))
[void](Step-NpState $si $ci (New-FakeInfo 'Song' 'Paused') ($n0 + 120000000))
Check 'idle: paused longer than the grace = nothing shown' (-not (Get-NpWantShown $ci (New-FakeInfo 'Song' 'Paused') $si $false '' ($n0 + 120000001)))
[void](Step-NpState $si $ci (New-FakeInfo 'Song' 'Playing') ($n0 + 130000000))
Check 'idle: playing again = shown again' (Get-NpWantShown $ci (New-FakeInfo) $si $false '' ($n0 + 130000001))
$none = [pscustomobject]@{ Available = $true; HasTrack = $false; Key = ''; Title = ''; Status = ''; Error = '' }
$sn = New-NpState; [void](Step-NpState $sn $ci $none $n0)
Check 'idle: no media session / no track = nothing shown (always mode too)' (-not (Get-NpWantShown $ci $none $sn $false '' $n0) -and -not (Get-NpWantShown $ci $null $sn $false '' $n0))
Check 'idle: stopped = nothing shown at once with hide-when-paused on (default)' (-not (Get-NpWantShown (ConvertTo-NowPlayingConfig @{ on = $true; mode = 'always' }) (New-FakeInfo 'Song' 'Stopped') $sn $false '' $n0))

# ---------- storage, backup ----------
$keepNp = $script:Store.settings.nowPlaying
Check 'declared in New-DefaultSettings (Merge-Settings keeps it)' ($null -ne (New-DefaultSettings).PSObject.Properties['nowPlaying'])
$loaded = New-DefaultSettings; $loaded.nowPlaying = [pscustomobject]@{ layout = 'poster'; scale = 5000 }
$ms = Merge-Settings $loaded
Check 'Merge-Settings keeps the stored object' ($ms.nowPlaying.layout -eq 'poster')
$script:Store.settings.nowPlaying = [pscustomobject]@{ layout = 'banner'; scale = 5000; font = 'Arial' }
$g1 = Get-NowPlayingConfig
Check 'Get-NowPlayingConfig cleans the stored value once and keeps handing out the same object' ($g1.layout -eq 'banner' -and $g1.scale -eq 200 -and [object]::ReferenceEquals($g1, (Get-NowPlayingConfig)) -and [object]::ReferenceEquals($g1, $script:Store.settings.nowPlaying))
$g1.theme = 'rose'; $g1.games = @('fortnite'); $g1.el.title.dx = 12
$bs = Get-BackupSettings
Check 'backup export carries the settings (and the hotkeys object keeps its np keys)' ($bs.PSObject.Properties['nowPlaying'] -and $bs.nowPlaying.theme -eq 'rose')
$raw = ConvertFrom-Json (ConvertTo-Json ([pscustomobject]@{ nowPlaying = $hostile; hotkeys = [pscustomobject]@{ npNext = 'Ctrl + Alt + 8'; npToggle = 'Ctrl + Shift + F9'; npPlay = '<script>' } }) -Depth 8)
$cs = ConvertTo-BackupSettings $raw
$bn = $cs['nowPlaying']
Check 'backup import: hostile settings.nowPlaying rebuilt and clamped' ($bn -and $bn.scale -eq 200 -and $bn.layout -eq 'card' -and (@($bn.games) -join ',') -eq 'fortnite,exe:game.exe' -and $bn.el.title.size -eq 48 -and $bn.font -eq 'Inter')
Check 'backup import: hotkeys np* kept as canonical combos, junk dropped' ($cs['hotkeys'].npNext -eq 'Ctrl + Alt + 8' -and $cs['hotkeys'].npToggle -eq 'Ctrl + Shift + F9' -and -not $cs['hotkeys'].npPlay)
Check 'backup import: a non-object nowPlaying is not taken' (-not (ConvertTo-BackupSettings ([pscustomobject]@{ nowPlaying = 'x' })).Contains('nowPlaying') -and -not (ConvertTo-BackupSettings ([pscustomobject]@{ nowPlaying = 7 })).Contains('nowPlaying'))
$fb = Join-Path $tmp 'np.fcbackup'
$script:Store.settings.hotkeys = [pscustomobject]@{ npNext = 'Ctrl + Alt + 8' }
$ex = Export-AppBackup $fb
$rb2 = Read-AppBackup $fb
Check 'export file: nowPlaying inside, reads back clean' ($ex.Ok -and ([IO.File]::ReadAllText($fb) -match '"nowPlaying"') -and $rb2.Ok -and $rb2.Backup.Settings['nowPlaying'].theme -eq 'rose' -and $rb2.Backup.Settings['nowPlaying'].games[0] -eq 'fortnite')
$script:Store.settings.nowPlaying = $keepNp; $script:NpCfgRef = $null; $script:Store.settings.hotkeys = [pscustomobject]@{}; Save-Store

# ---------- reader, drawing, window, service, hotkeys: separate STA process ----------
Write-Host "Now playing: reader, card, window, service (separate process, off screen)" -ForegroundColor Cyan
$npv = Join-Path $tmp 'np-views.ps1'
@'
param($Root, $Work)
. (Join-Path $Root 'src\core\Paths.ps1')   # Tx
$ErrorActionPreference = 'Stop'
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class Win32Probe { [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i); public static int Ex(IntPtr h) { return GetWindowLong(h, -20); } }'
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms','System.Drawing' -ErrorAction Stop
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Decor', 'NowPlaying', 'Storage', 'NetChoice', 'Games', 'Modules') { . (Join-Path $Root "src\core\$f.ps1") }
. (Join-Path $Root 'src\app\Product.ps1'); . (Join-Path $Root 'src\app\Hotkeys.ps1')
$script:Store = New-DefaultStore; $script:Headless = $true
$global:hkCalls = 0
function Update-ModuleHotkeys { $global:hkCalls++; return @() }   # never a real global hotkey in a test
function Save-Store { }
function Update-Ui { }
function Rr([string]$Name, $Cond) { "$([int][bool]$Cond)|$Name" }
function Pump([int]$Ms) { $e = [DateTime]::UtcNow.AddMilliseconds($Ms); while ([DateTime]::UtcNow -lt $e) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 } }
$area = New-Object Drawing.Rectangle -30000, -30000, 1920, 1040
[ScreenFit]::TestArea = $area

# --- the reader never throws; unavailable = a reason, available = a reading
$m = New-Object NpMedia
$r = $m.ReadNow()
Rr "reader: a reading comes back without an exception (available=$($r.Available), session=$($r.HasSession), error='$($r.Error)')" ($r -and ($r.Available -or $r.Error))
Rr 'reader: availability is a plain yes / no with a reason when no' ([NpMedia]::IsAvailable -or [NpMedia]::UnavailableReason)
$m.Last = $r; Rr 'reader: Poll on a pool thread never blocks (returns at once)' ($(([Diagnostics.Stopwatch]::StartNew()) | ForEach-Object { [void]$m.Poll(); $_.ElapsedMilliseconds }) -lt 500)
Pump 600
$m.Dispose()

# --- drawing: five layouts, toggles, scale, marquee
$info = [NpInfo]::Sample(); $info.Status = 'Paused'; $info.PositionSec = 83; $info.StampTicks = 0; $info.SampleDoc = $null; $sizes = @{}   # a still reading (the live sample plays on)
foreach ($l in 'card', 'minimal', 'compact', 'banner', 'poster') {
    $s = New-Object NpStyle; $s.Layout = $l
    $bm = [NpRenderer]::Render($s, $info, $null, 0); $sizes[$l] = $bm.Size; $ok = ($bm.Width -gt 100 -and $bm.Height -gt 30); $bm.Dispose()
    Rr "layout $l draws ($($sizes[$l].Width)x$($sizes[$l].Height))" $ok
}
Rr 'poster is tall, banner is wide, compact is the smallest card' ($sizes['poster'].Height -gt $sizes['card'].Height -and $sizes['banner'].Width -gt $sizes['card'].Width -and $sizes['compact'].Width -lt $sizes['card'].Width)
$s = New-Object NpStyle; $p1 = [NpRenderer]::Plan($s, $info); $s.Album.On = $false; $s.Art.On = $false; $s.Progress.On = $false; $p2 = [NpRenderer]::Plan($s, $info)
Rr 'turning cover / album / progress off makes the card smaller' ($p2.H -lt $p1.H -and -not $p2.HasArt -and -not $p2.HasBar)
$s = New-Object NpStyle; $s.Scale = 200; $p3 = [NpRenderer]::Plan($s, $info); Rr 'size 200 % doubles the card' ($p3.W -eq $p1.W * 2)
$s = New-Object NpStyle; $s.Time.On = $true; $p4 = [NpRenderer]::Plan($s, $info); Rr 'time row adds height and shows 1:23 / 4:03' ($p4.H -gt $p1.H -and $p4.TimeL -eq '1:23' -and $p4.TimeR -eq '4:03')
$long = [NpInfo]::Sample(); $long.Status = 'Paused'; $long.SampleDoc = $null; $long.Title = 'A very very long title that cannot fit on one line of a small card at all'
$s = New-Object NpStyle; $s.Scroll = 'auto'; $pa = [NpRenderer]::Plan($s, $long); $pb = [NpRenderer]::Plan($s, $info)
Rr 'scroll auto: a long title animates, a short one does not' ($pa.Animated -and -not $pb.Animated)
$s.Scroll = 'off'; Rr 'scroll off: nothing animates' (-not [NpRenderer]::Plan($s, $long).Animated)
$s.Scroll = 'always'; Rr 'scroll always: even a short title animates' ([NpRenderer]::Plan($s, $info).Animated)
function PixDiff($a, $b) { $n = 0; for ($x = 0; $x -lt $a.Width; $x += 3) { for ($y = 0; $y -lt $a.Height; $y += 3) { if ($a.GetPixel($x, $y).ToArgb() -ne $b.GetPixel($x, $y).ToArgb()) { $n++ } } }; $n }
$s = New-Object NpStyle; $s.Scroll = 'auto'
$f1 = [NpRenderer]::Render($s, $long, $null, 0); $f2 = [NpRenderer]::Render($s, $long, $null, 3.0); $f3 = [NpRenderer]::Render($s, $info, $null, 0); $f4 = [NpRenderer]::Render($s, $info, $null, 3.0)
Rr 'marquee: the picture changes with time, a still card does not' ((PixDiff $f1 $f2) -gt 5 -and (PixDiff $f3 $f4) -eq 0); foreach ($b in $f1, $f2, $f3, $f4) { $b.Dispose() }
$s = New-Object NpStyle; $s.BgStyle = 'none'; $s.Art.On = $false; $bm = [NpRenderer]::Render($s, $info, $null, 0); Rr 'flat style with no background: corner pixel stays transparent' ($bm.GetPixel(1, 1).A -eq 0); $bm.Dispose()
$s = New-Object NpStyle; $bm = [NpRenderer]::Render($s, $info, $null, 0); Rr 'solid style: corner transparent (rounded), middle opaque-ish' ($bm.GetPixel(0, 0).A -eq 0 -and $bm.GetPixel(200, 60).A -gt 100); $bm.Dispose()
$art = New-Object Drawing.Bitmap 40, 60; $g = [Drawing.Graphics]::FromImage($art); $g.Clear([Drawing.Color]::FromArgb(255, 220, 30, 30)); $g.Dispose()
$ms = New-Object IO.MemoryStream; $art.Save($ms, [Drawing.Imaging.ImageFormat]::Png); $bytes = $ms.ToArray(); $art.Dispose()
$dec = [NpArt]::Decode($bytes); Rr 'cover bytes decode to our own bitmap; junk gives none' ($dec -and $dec.Width -eq 40 -and $null -eq [NpArt]::Decode([byte[]](1..40)) -and $null -eq [NpArt]::Decode($null))
$s = New-Object NpStyle; $s.ArtShape = 'circle'; $pl = [NpRenderer]::Plan($s, $info); $bm = [NpRenderer]::Paint($pl, $s, $dec, 0, $false)
$cx = $pl.Art.X + $pl.Art.Width / 2; $cy = $pl.Art.Y + $pl.Art.Height / 2
Rr 'cover drawn (red at its centre, circle corner not red)' ($bm.GetPixel([int]$cx, [int]$cy).R -gt 150 -and $bm.GetPixel([int]$cx, [int]$cy).G -lt 80 -and $bm.GetPixel($pl.Art.X + 2, $pl.Art.Y + 2).R -lt 150); $bm.Dispose(); $dec.Dispose()
$weird = New-Object NpInfo; $weird.Available = $true; $weird.Title = ('W' * 3000); $weird.Artist = "line1`nline2`t"; $weird.DurationSec = -5; $weird.PositionSec = 1e12
$s = New-Object NpStyle; $s.Font = 'No Such Font 9000'; $bm = [NpRenderer]::Render($s, $weird, $null, 99999); Rr 'hostile track data and a missing font still draw' ($bm.Width -gt 0); $bm.Dispose()
foreach ($ps in 'knob', 'bar', 'line', 'dots', 'blocks') { $s = New-Object NpStyle; $s.ProgStyle = $ps; $bm = [NpRenderer]::Render($s, $info, $null, 0); $bm.Dispose() }; Rr 'five progress styles draw' $true
$cfgx = ConvertTo-NowPlayingConfig @{ layout = 'banner'; scale = 130; font = 'Segoe UI'; el = @{ title = @{ color = '#FF0000'; size = 20; dx = 4 } }; showApp = $true; artShape = 'circle' }
$sx = New-NpStyle $cfgx
Rr 'the style carries every setting (layout, scale, font, element colour / size / offset, shape)' ($sx.Layout -eq 'banner' -and $sx.Scale -eq 130 -and $sx.Font -eq 'Segoe UI' -and $sx.Title.Color.R -eq 255 -and $sx.Title.Size -eq 20 -and $sx.Title.Dx -eq 4 -and $sx.App.On -and $sx.ArtShape -eq 'circle')
$pv = New-Object NpPreview; $pv.SetBounds(0, 0, 600, 150); $pv.Set($sx, $info); $pbm = New-Object Drawing.Bitmap 600, 150; $pv.DrawToBitmap($pbm, (New-Object Drawing.Rectangle 0, 0, 600, 150))
Rr 'preview draws; its timer is off while hidden / nothing moves' ($pbm.GetPixel(300, 75).A -gt 0 -and -not $pv.TimerRunning); $pbm.Dispose(); $pv.Dispose()

# --- window: click-through, never activated, hidden from capture, animation timer only while it moves, off screen
$main = New-Object Windows.Forms.Form
[CaptureGuard]::Configure($true, $true, $main)
$w = New-Object NpWindow
$st1 = New-NpStyle (ConvertTo-NowPlayingConfig @{ anchor = 'br'; offX = 30; offY = 40; enter = 'fade'; exit = 'fade'; animMs = 100; scroll = 'off' })
$w.Apply($st1, $info)
Rr 'window: nothing shown, no timer before it is asked to show' (-not $w.Visible -and -not $w.TimerRunning -and $w.Phase -eq 0)
$w.SetShown($true)
Rr 'window: shown, entering, timer running' ($w.Visible -and $w.Phase -eq 1 -and $w.TimerRunning)
$ex = [Win32Probe]::Ex($w.Handle)
Pump 400
Rr 'window: entrance over -> shown, timer stopped (a still card costs nothing)' ($w.Phase -eq 2 -and -not $w.TimerRunning -and $w.Renders -gt 1)
Rr 'window: placed at the bottom right of the (fake, off-screen) working area' ($w.Spot.X + $w.CardSize.Width + 30 -eq $area.Right -and $w.Spot.Y + $w.CardSize.Height + 40 -eq $area.Bottom)
Rr 'window: click-through, layered, never activated, topmost, tool window' (($ex -band 0x20) -and ($ex -band 0x80000) -and ($ex -band 0x08000000) -and ($ex -band 0x8) -and ($ex -band 0x80))
Rr 'window: hidden from screen capture like the other overlays (streamer mode)' ([CaptureGuard]::Query($w.Handle) -eq [CaptureGuard]::ExcludeFromCapture)
$w.EditMode = $true; $ex2 = [Win32Probe]::Ex($w.Handle); $w.EditMode = $false; $ex3 = [Win32Probe]::Ex($w.Handle)
Rr 'window: Move mode takes the mouse, then click-through again' (-not ($ex2 -band 0x20) -and ($ex3 -band 0x20))
$w.SetShown($false)
Rr 'window: leaving = exit animation with its timer' ($w.Phase -eq 3 -and $w.TimerRunning)
Pump 400
Rr 'window: gone after the exit, timer stopped' ($w.Phase -eq 0 -and -not $w.Visible -and -not $w.TimerRunning)
$st2 = New-NpStyle (ConvertTo-NowPlayingConfig @{ enter = 'none'; exit = 'none'; scroll = 'off' })
$w.Apply($st2, $info); $w.SetShown($true)
Rr 'window: no animation = shown at once, no timer' ($w.Phase -eq 2 -and -not $w.TimerRunning)
$long2 = [NpInfo]::Sample(); $long2.Title = 'A very very long title that cannot fit on one line of a small card at all'
$w.Apply((New-NpStyle (ConvertTo-NowPlayingConfig @{ enter = 'none'; exit = 'none'; scroll = 'auto' })), $long2)
Rr 'window: a long title scrolls = timer runs while shown' ($w.TimerRunning)
$n0 = $w.Renders; Pump 300
Rr 'window: the scrolling card redraws on its own' ($w.Renders -gt $n0 + 3)
$w.SetShown($false)
Rr 'window: hidden = scroll timer stopped' (-not $w.Visible -and -not $w.TimerRunning)
$w.Dispose(); Rr 'window: disposed' ($w.IsDisposed)
[CaptureGuard]::Configure($false, $true, $main); $main.Dispose()

# --- the module: Off costs nothing, On starts the service, Off puts everything away
$script:Headless = $false
$script:App.DataDir = $env:TRYHARD_DATA
function Test-Playing { $true }
Rr 'module registered: On screen group, New, master switch, page NowPlaying, off by default' ((Get-Module 'nowplaying').Master -and (Get-Module 'nowplaying').New -and (Get-Module 'nowplaying').Page -eq 'NowPlaying' -and -not (Get-Module 'nowplaying').On -and $script:AllPages['NowPlaying'] -eq 'Build-NowPlayingPage')
Rr 'off at the start: no timer, no window, no reader, not Active, hotkeys not part of the product' (-not (Test-NowPlayingRunning) -and -not $script:Np.Timer -and -not $script:Np.Win -and -not $script:Np.Media -and -not (Get-ModuleActive 'nowplaying') -and -not (Test-HotkeyInProduct 'npNext'))
$res = Set-ModuleActive 'nowplaying' $true
Rr "master switch On: Active, in use, service started ($($res.Message))" ($res.Ok -and $res.Active -and (Get-ModuleActive 'nowplaying') -and (Test-ModuleEnabled 'nowplaying') -and (Test-NowPlayingRunning) -and $script:Np.Timer -and $script:Np.Timer.Enabled -and $script:Np.Media)
Rr 'master switch On: the hotkeys are (re)registered through the shared system, and now belong to the product' ($global:hkCalls -ge 1 -and (Test-HotkeyInProduct 'npNext') -and (Test-HotkeyInProduct 'npPlay'))
# a fake reader stands in for the music (duck typing): the real card window appears (off screen) and goes
$fake = [pscustomobject]@{ Last = (New-Object NpInfo); Sent = @() }
$fake.Last.Available = $true; $fake.Last.HasSession = $true; $fake.Last.Title = 'Fake song'; $fake.Last.Artist = 'Fake artist'; $fake.Last.Status = 'Playing'; $fake.Last.DurationSec = 100
Add-Member -InputObject $fake -MemberType ScriptMethod -Name Poll -Value { $true }
Add-Member -InputObject $fake -MemberType ScriptMethod -Name Command -Value { param($w) $this.Sent += $w }
Add-Member -InputObject $fake -MemberType ScriptMethod -Name Dispose -Value { }
try { $script:Np.Media.Dispose() } catch { }; $script:Np.Media = $fake
$cfgN = Get-NowPlayingConfig; $cfgN.mode = 'always'; $cfgN.enter = 'none'; $cfgN.exit = 'none'
Invoke-NpTick
Rr 'tick: a playing track in always mode shows the card (window created, shown)' ($script:Np.Win -and $script:Np.Win.Visible -and $script:Np.Win.Phase -eq 2 -and $script:Np.Shown)
Rr 'tick: the window is a real NpWindow in the open forms (so Close-AllOverlayWindows / quit finds it)' (@([Windows.Forms.Application]::OpenForms | Where-Object { $_ -is [NpWindow] }).Count -eq 1)
$fake.Last.Status = 'Paused'; Invoke-NpTick
Rr 'tick: paused = the card goes away' (-not $script:Np.Win.Visible -and -not $script:Np.Shown)
$fake.Last.Status = 'Playing'; Invoke-NpTick
$on = Switch-NowPlayingCard
Rr 'hotkey show / hide: toggles the card' ((-not $on) -and -not $script:Np.Win.Visible -and (Switch-NowPlayingCard) -and $script:Np.Win.Visible)
$script:Headless = $true
Invoke-ModuleHotkey 'npNext'; Invoke-ModuleHotkey 'npPrev'; Invoke-ModuleHotkey 'npPlay'
Rr "hotkeys next / previous / play go to the media session ($($fake.Sent -join ','))" (($fake.Sent -join ',') -eq 'next,prev,play')
$script:Headless = $false
$cfgN.mode = 'change'; $cfgN.seconds = 2; $fake.Last.Title = 'Another song'; $script:Np.State.Until = 0; $script:Np.State.Hidden = $false
Invoke-NpTick
Rr 'change mode: a new track shows the card ...' ($script:Np.Win.Visible)
$script:Np.State.Until = [DateTime]::UtcNow.Ticks - 10; Invoke-NpTick
Rr '... and it goes away when the seconds are up' (-not $script:Np.Win.Visible)
Start-NowPlayingMove | Out-Null
Rr 'Move on screen: the sample card shows and takes the mouse' ($script:Np.Win.Visible -and $script:Np.Win.EditMode -and (Test-NowPlayingMoving))
$script:Np.Win.PermX = 250; $script:Np.Win.PermY = 750; Save-NpPosition
Rr 'dragging saves a free position' ($cfgN.anchor -eq 'free' -and $cfgN.x -eq 250 -and $cfgN.y -eq 750)
Stop-NowPlayingMove
Rr 'Move ends: click-through again, card away' (-not $script:Np.Win.EditMode -and -not $script:Np.Win.Visible -and -not (Test-NowPlayingMoving))
Reset-NowPlayingPosition; Rr 'Reset position: top centre with a margin (own slot, away from stats and the pad overlay)' ($cfgN.anchor -eq 'tc' -and $cfgN.offY -eq 24 -and $cfgN.y -eq 0)
$res = Set-ModuleActive 'nowplaying' $false
Rr "master switch Off: nothing left (timer, window, reader), hotkeys released ($($res.Message))" ($res.Ok -and -not $res.Active -and -not (Test-NowPlayingRunning) -and -not $script:Np.Timer -and -not $script:Np.Win -and -not $script:Np.Media -and @([Windows.Forms.Application]::OpenForms | Where-Object { $_ -is [NpWindow] }).Count -eq 0 -and -not (Test-HotkeyInProduct 'npNext'))
Rr 'Off again: a tick does nothing, no window appears' ($(Invoke-NpTick; $true) -and -not $script:Np.Win)
[void](Set-ModuleActive 'nowplaying' $true); [void](Set-ModuleActive 'nowplaying' $false); Stop-NowPlaying
Rr 'On / Off / Off: still nothing running' (-not $script:Np.Timer -and -not $script:Np.Win)
[void](Set-ModuleActive 'nowplaying' $true); Stop-NowPlaying
Rr 'quit path (Stop-NowPlaying): stops everything even when the module is still on' (-not $script:Np.Timer -and -not $script:Np.Media -and -not (Test-NowPlayingRunning))
$cfgN.on = $false

# --- hotkeys: shared system, conflict detection
[void](Set-ModuleEnabled 'nowplaying' $true); $cfgN.on = $true
$null = Get-HotkeySettings
Set-HotkeyBinding 'npNext' 'Ctrl + Alt + N'
Rr 'hotkeys: np keys are in the shared list (4)' (@($script:NpHotkeyDefs.Keys | Where-Object { $script:ModuleHotkeyKeys -contains $_ -and $script:HotkeyDefs.Contains($_) }).Count -eq 4)
Rr 'hotkey conflict: the same combo on another np key / another module is refused with the owner named' ((Find-HotkeyConflict 'npPlay' 'Ctrl + Alt + N') -eq 'Next track' -and (Find-HotkeyConflict 'crosshair' 'ctrl+alt+n') -eq 'Next track' -and -not (Find-HotkeyConflict 'npNext' 'Ctrl + Alt + N'))
$cfgN.on = $false
Rr 'hotkey conflict: a module that is Off blocks nothing' (-not (Find-HotkeyConflict 'npPlay' 'Ctrl + Alt + N'))
Set-HotkeyBinding 'tryhard' 'Ctrl + Shift + F11'; $cfgN.on = $true
Rr 'hotkey conflict: also with the other modules keys' ((Find-HotkeyConflict 'npToggle' 'Ctrl + Shift + F11') -eq 'Activate / Back to normal' -and (Get-HotkeyBinding 'npNext') -eq 'Ctrl + Alt + N')
Rr 'hotkeys: a bare letter is refused like everywhere else' ($null -eq (ConvertTo-BindingSpec 'N'))

# --- v2: playing bars, colour effects, idle motion, lyrics
Add-Type -TypeDefinition 'using System; public static class NpFake { public static string Last = "", Body = ""; public static int Calls; public static string Do(string u) { Last = u; Calls++; return Body; } }'
Rr 'playing bars: a playing track animates, a paused one does not, bars off = nothing moves' (([NpRenderer]::Plan((New-Object NpStyle), [NpInfo]::Sample())).Animated -and -not ([NpRenderer]::Plan((New-Object NpStyle), $info)).Animated -and -not (& { $q = New-Object NpStyle; $q.Eq.On = $false; ([NpRenderer]::Plan($q, [NpInfo]::Sample())).Animated }))
$s = New-Object NpStyle; $s.TextSpec = [ColorFx]::RainbowSpec; $s.FxClock = 0.0
$pf = [NpRenderer]::Plan($s, $info); $r0 = [NpRenderer]::Paint($pf, $s, $null, 0, $false); $s.FxClock = 1.5; $r1 = [NpRenderer]::Paint($pf, $s, $null, 0, $false)
Rr 'rainbow text: animated, and the picture changes with the colour clock' ($pf.Animated -and (PixDiff $r0 $r1) -gt 5); $r0.Dispose(); $r1.Dispose()
$s = New-Object NpStyle; $s.TextSpec = [ColorFx]::RainbowSpec; $s.SyncFx = $false; $pf = [NpRenderer]::Plan($s, $info)
$r0 = [NpRenderer]::Paint($pf, $s, $null, 0, $false); $r1 = [NpRenderer]::Paint($pf, $s, $null, 2.0, $false)
Rr 'own clock (not synced): the effect follows the card time' ((PixDiff $r0 $r1) -gt 5); $r0.Dispose(); $r1.Dispose()
$s = New-Object NpStyle; $s.Motion = 'float'; Rr 'idle motion makes the card animated, none does not' (([NpRenderer]::Plan($s, $info)).Animated -and -not ([NpRenderer]::Plan((New-Object NpStyle), $info)).Animated)
$s = New-Object NpStyle; $s.Motion = 'shimmer'; $pf = [NpRenderer]::Plan($s, $info); $r0 = [NpRenderer]::Paint($pf, $s, $null, 2.0, $false); $r1 = [NpRenderer]::Paint($pf, $s, $null, 0.6, $false); $r2 = [NpRenderer]::Paint($pf, $s, $null, 3.0, $false)
Rr 'shimmer: a light band crosses the card, then rests' ((PixDiff $r0 $r1) -gt 5 -and (PixDiff $r0 $r2) -eq 0); foreach ($b in $r0, $r1, $r2) { $b.Dispose() }
$dec2 = New-Object Drawing.Bitmap 20, 20; $g2 = [Drawing.Graphics]::FromImage($dec2); $g2.Clear([Drawing.Color]::FromArgb(255, 20, 90, 230)); $g2.Dispose()
$dm = [NpArt]::Dominant($dec2); Rr 'cover colour: a blue cover gives a blue main colour, no cover gives none' ($dm.B -gt 150 -and $dm.B -gt $dm.R -and [NpArt]::Dominant($null).IsEmpty); $dec2.Dispose()
# lyrics text
$lr = [NpLyricDoc]::Parse("[ar:someone]`n[00:01.50]one`n[00:03.00][00:10.00]two`n[00:05]three`njunk line")
Rr 'LRC: stamps (several per line), tags ignored, sorted by time' ($lr.Count -eq 4 -and $lr.L[0] -eq 'one' -and $lr.L[1] -eq 'two' -and $lr.L[2] -eq 'three' -and $lr.L[3] -eq 'two' -and $lr.IndexAt(0.5) -eq -1 -and $lr.IndexAt(4) -eq 1 -and $lr.IndexAt(99) -eq 3)
Rr 'LRC: junk and null give no lines' ([NpLyricDoc]::Parse('hello').Count -eq 0 -and [NpLyricDoc]::Parse($null).Count -eq 0)
Rr 'JSON string reader: escapes decoded, null / missing = none' (([NpLyricsStore]::JsonStr('{"a":"x\ny\"z\u0041","syncedLyrics":null}', 'a')) -eq "x`ny`"zA" -and $null -eq [NpLyricsStore]::JsonStr('{"syncedLyrics":null}', 'syncedLyrics') -and $null -eq [NpLyricsStore]::JsonStr('{}', 'a'))
# lyrics lookup (a fake network: nothing leaves this PC in a test)
[NetGate]::Allowed = $true   # the internet choice (src\native\NetGate.cs) is 'Yes' for the lookups below; 'No': tests\NetGateTests.ps1
$lyDir = Join-Path $Work 'lyrics'; [NpLyricsStore]::CacheDir = $lyDir
[NpLyricsStore]::Fetch = [Delegate]::CreateDelegate([Func[string, string]], [NpFake].GetMethod('Do'))
function Wait-Ly($st) { $e = [DateTime]::UtcNow.AddSeconds(4); while ($st.State -eq 'loading' -and [DateTime]::UtcNow -lt $e) { Start-Sleep -Milliseconds 20 } }
$ti = [NpInfo]::Sample(); $ti.SampleDoc = $null; $ti.Title = 'Midnight City'; $ti.Artist = 'M83'; $ti.Album = 'Hurry Up'
[NpFake]::Body = '{"id":1,"syncedLyrics":"[00:01.00]hello\n[00:05.00]world"}'
$ls = New-Object NpLyricsStore; $ls.Want($ti)
Rr 'lyrics OFF (the default): no lookup, nothing sent' ($ls.State -eq 'idle' -and [NpFake]::Calls -eq 0 -and $ls.Requests -eq 0)
$ls.Enabled = $true; $nt = [NpInfo]::Sample(); $nt.SampleDoc = $null; $nt.DurationSec = 0; $ls.Want($nt)
Rr 'no player timeline (length 0): no lookup, nothing sent' ($ls.State -eq 'idle' -and [NpFake]::Calls -eq 0)
$ls.Want($ti); Wait-Ly $ls
Rr 'lyrics ON: found, two lines, one request carrying only artist / track / album / length' ($ls.State -eq 'found' -and $ls.Requests -eq 1 -and $ti.Store -eq $null -and [NpFake]::Last -match '^https://lrclib\.net/api/get\?artist_name=M83&track_name=Midnight%20City&album_name=Hurry%20Up&duration=243$')
$ti.Store = $ls; Rr 'the track reads its lines from the store' ($ti.Doc -and $ti.Doc.Count -eq 2 -and $ti.Doc.L[1] -eq 'world')
$c0 = [NpFake]::Calls; $ls2 = New-Object NpLyricsStore; $ls2.Enabled = $true; $ls2.Want($ti); Wait-Ly $ls2
Rr 'cached on this PC: the same song is not asked twice' ($ls2.State -eq 'found' -and [NpFake]::Calls -eq $c0 -and @(Get-ChildItem $lyDir -Filter *.lrc).Count -eq 1)
[NpFake]::Body = $null; $ti2 = [NpInfo]::Sample(); $ti2.SampleDoc = $null; $ti2.Title = 'Nothing'; $ti2.Artist = 'Nobody'; $ls2.Want($ti2); Wait-Ly $ls2
$ti2.Store = $ls2; $c1 = [NpFake]::Calls; $ls3 = New-Object NpLyricsStore; $ls3.Enabled = $true; $ls3.Want($ti2); Wait-Ly $ls3
Rr 'no lyrics found: state none, no lines, and the miss is remembered (not asked again)' ($ls2.State -eq 'none' -and -not $ti2.Doc -and $ls3.State -eq 'none' -and [NpFake]::Calls -eq $c1 -and @(Get-ChildItem $lyDir -Filter *.none).Count -eq 1)
$ls.Enabled = $false; $ls.Want($ti)
Rr 'switching lyrics off clears them at once' ($ls.State -eq 'idle' -and -not $ti.Doc)
[NpLyricsStore]::Fetch = $null; [NetGate]::Allowed = $false
# lyrics on the card
$sl = New-Object NpStyle; $sl.Lyric.On = $true; $sl.LyricLines = 3
$pL = [NpRenderer]::Plan($sl, [NpInfo]::Sample()); $lyl = @($pL.Lines | Where-Object { $_.Lyric }); $cur = @($pL.Lines | Where-Object { $_.Current })
Rr 'card + lyrics: one-line header "title - artist", three lyric lines, one is current, the others fade' ($pL.Lines[0].Text -eq 'Midnight City - M83' -and $lyl.Count -eq 3 -and $cur.Count -eq 1 -and @($lyl | Where-Object { -not $_.Current -and $_.Alpha -lt 1 }).Count -eq 2 -and $pL.Animated)
$sl.Lyric.On = $false; $pN = [NpRenderer]::Plan($sl, [NpInfo]::Sample())
Rr 'lyrics off: the card is the usual one (separate title / artist lines)' (@($pN.Lines | Where-Object { $_.Lyric }).Count -eq 0 -and $pN.Lines[0].Text -eq 'Midnight City')
# line change animation: only for a moment after each change, then nothing is redrawn until the next line (one wake-up)
function New-LyrInfo([double]$Since) { $i = [NpInfo]::Sample(); $i.PositionSec = $i.SampleDoc.T[3] + $Since; $i.StampTicks = [DateTime]::UtcNow.Ticks; $i }
$sa = New-Object NpStyle; $sa.Layout = 'lyrics'; $sa.Lyric.On = $true; $sa.LyricLines = 3; $sa.Eq.On = $false; $sa.Art.On = $false; $sa.Progress.On = $false; $sa.Title.On = $false; $sa.Artist.On = $false; $sa.Album.On = $false
Rr 'lyrics anim default: slide' ($sa.LyricAnim -eq 'slide')
$pMid = [NpRenderer]::Plan($sa, (New-LyrInfo 2.0))
Rr "between two lines: not animated (no timer, no CPU), one wake-up when the next line starts ($([Math]::Round($pMid.WakeSec, 2)) s)" (-not $pMid.Animated -and $pMid.WakeSec -gt 1.9 -and $pMid.WakeSec -lt 2.1)
$pNew = [NpRenderer]::Plan($sa, (New-LyrInfo 0.05)); $curNew = @($pNew.Lines | Where-Object { $_.Current })[0]
Rr 'slide: just after a change it animates and the lines sit lower, gliding up' ($pNew.Animated -and $curNew.Box.Y -gt (@($pMid.Lines | Where-Object { $_.Current })[0]).Box.Y -and -not $pNew.LyricClip.IsEmpty)
$sa.LyricAnim = 'words'; $pW = [NpRenderer]::Plan($sa, (New-LyrInfo 0.1)); $curW = @($pW.Lines | Where-Object { $_.Current })[0]
Rr 'word by word: the sung line is partly revealed, whole again later' ($pW.Animated -and $curW.Reveal -gt 0 -and $curW.Reveal -lt 1 -and (@(([NpRenderer]::Plan($sa, (New-LyrInfo 2.0))).Lines | Where-Object { $_.Current })[0]).Reveal -eq 1)
$sa.LyricAnim = 'none'; Rr 'none: never animated, still one wake-up per line' (-not ([NpRenderer]::Plan($sa, (New-LyrInfo 0.05))).Animated -and ([NpRenderer]::Plan($sa, (New-LyrInfo 0.05))).WakeSec -gt 0)
$sa.LyricAnim = 'fade'; $sa.LyricAlign = 'right'; $sa.LyricFont = 'Segoe UI'
$pF = [NpRenderer]::Plan($sa, (New-LyrInfo 0.05)); $curF = @($pF.Lines | Where-Object { $_.Current })[0]
Rr 'fade + own font + right aligned: the sung line fades in, drawn in its own font, right aligned' ($curF.Alpha -lt 0.5 -and $curF.Right -and -not $curF.Center -and $curF.F.FontFamily.Name -eq 'Segoe UI')
$bmpF = [NpRenderer]::Render($sa, (New-LyrInfo 0.05), $null, 0); Rr 'every animation frame draws' ($bmpF.Width -gt 1); $bmpF.Dispose()
$sa.LyricAnim = 'words'; $bmpW = [NpRenderer]::Render($sa, (New-LyrInfo 0.1), $null, 0); Rr 'word by word frame draws' ($bmpW.Width -gt 1); $bmpW.Dispose()
$sl.Lyric.On = $true; $sl.LyricLines = 5; Rr 'lines shown follows the setting (5)' (@(([NpRenderer]::Plan($sl, [NpInfo]::Sample())).Lines | Where-Object { $_.Lyric }).Count -eq 5)
$bmL = [NpRenderer]::Render($sl, [NpInfo]::Sample(), $null, 0); Rr 'a card with lyrics draws' ($bmL.Width -gt 100 -and $bmL.Height -gt 100); $bmL.Dispose()
$so = New-Object NpStyle; $so.Layout = 'lyrics'; $so.Lyric.On = $true; $so.Art.On = $false; $so.Title.On = $false; $so.Artist.On = $false; $so.Album.On = $false; $so.Progress.On = $false; $so.Time.On = $false; $so.Eq.On = $false; $so.BgStyle = 'none'
$pO = [NpRenderer]::Plan($so, [NpInfo]::Sample()); $none = [NpInfo]::Sample(); $none.SampleDoc = $null; $pE = [NpRenderer]::Plan($so, $none)
Rr 'lyrics-only layout: just the sung lines, centred; with nothing to sing the card is empty (1 x 1, nothing on screen)' ($pO.Lines.Count -eq 3 -and -not $pO.HasArt -and $pO.Lines[0].Center -and $pE.Empty -and $pE.W -eq 1)

# --- idle service: nothing playing = no window at all, bars still unless it plays
$sIdle = New-Object NpStyle
Rr 'idle: bars rest (no animation) when the track is paused, move only while it plays' (-not ([NpRenderer]::Plan($sIdle, $info)).Animated -and ([NpRenderer]::Plan($sIdle, [NpInfo]::Sample())).Animated)

# --- page source sanity (built in the click harness / -Shots, not here)
$pg = [IO.File]::ReadAllText((Join-Path $Root 'src\app\NowPlayingPage.ps1'))
Rr 'page: Simple / Advanced, preview, Move, Test, font picker with all installed fonts, hotkey boxes named HkBox_np*' ($pg -match 'Simple' -and $pg -match 'Advanced' -and $pg -match 'NpPreview' -and $pg -match 'Switch-NpMove' -and $pg -match 'FontPickerList' -and $pg -match 'HkBox_\$key' -and $pg -match 'NpHotkeyKeys')
'done'
'@ | Set-Content -LiteralPath $npv -Encoding UTF8
$npw = Join-Path $tmp 'np-views-work'; New-Item -ItemType Directory -Force $npw | Out-Null
$nprun = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $npv -Root $script:Root -Work $npw 2>&1 | ForEach-Object { [string]$_ })
$npDone = $false
foreach ($l in $nprun) {
    if ($l -match '^([01])\|(.*)$') { Check "np: $($Matches[2])" ($Matches[1] -eq '1') }
    elseif ($l -eq 'done') { $npDone = $true }
    elseif ($l.Trim()) { Write-Host "   $l" -ForegroundColor DarkYellow }
}
Check 'np: the separate process ran to the end' $npDone
