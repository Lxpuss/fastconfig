# Quick menu v3, module hotkeys, session overlay (dot-sourced by Run-Tests.ps1: Check, $tmp, $script:Root exist).
. (Join-Path $script:Root 'src\core\Session.ps1')
. (Join-Path $script:Root 'src\app\Hotkeys.ps1')

Write-Host ''
Write-Host 'Hotkeys, session overlay' -ForegroundColor Cyan

# ---- binding parser ----
$b = ConvertTo-BindingSpec 'ctrl + shift + k'
Check 'binding: canonical text and codes' ($b -and $b.Text -eq 'Ctrl + Shift + K' -and $b.Mods -eq 6 -and $b.Vk -eq 0x4B)
$b = ConvertTo-BindingSpec 'Shift+Alt+Ctrl+Win+F13'
Check 'binding: modifier order Ctrl/Alt/Shift/Win, F13' ($b -and $b.Text -eq 'Ctrl + Alt + Shift + Win + F13' -and $b.Vk -eq 0x7C)
Check 'binding: bare F key allowed, Insert / PageDown need Ctrl or Alt (editing keys)' ((ConvertTo-BindingSpec 'F1').Vk -eq 0x70 -and $null -eq (ConvertTo-BindingSpec 'ins') -and $null -eq (ConvertTo-BindingSpec 'Page Down') -and (ConvertTo-BindingSpec 'Alt + ins').Text -eq 'Alt + Insert' -and (ConvertTo-BindingSpec 'Ctrl + Page Down').Vk -eq 0x22)
Check 'binding: numpad needs a modifier' ($null -eq (ConvertTo-BindingSpec 'Num 5') -and (ConvertTo-BindingSpec 'Alt + Num 5').Vk -eq 0x65)
Check 'binding: invalid input rejected' ($null -eq (ConvertTo-BindingSpec 'K') -and $null -eq (ConvertTo-BindingSpec 'Ctrl + Ctrl + K') -and $null -eq (ConvertTo-BindingSpec 'Ctrl + A + B') -and $null -eq (ConvertTo-BindingSpec 'Ctrl + F25') -and $null -eq (ConvertTo-BindingSpec '') -and $null -eq (ConvertTo-BindingSpec 'Ctrl + '))

# ---- binding model + conflicts ----
$script:Store = New-DefaultStore
$s = $script:Store.settings
$s.hotkey = 'Ctrl + Alt + T'; $s.hotkeyEnabled = $true; $s.quickMenuKey = 'F1'; $s.quickMenu = $true
$s.hotkeys = [pscustomobject]@{ crosshair = 'alt+x'; overlays = 'nonsense'; perf = 42; extra = 'Ctrl + Q' }
$h = Get-HotkeySettings
Check 'hotkeys: settings cleaned (bad values -> none, unknown keys dropped)' ($h.crosshair -eq 'Alt + X' -and $h.overlays -eq '' -and $h.perf -eq '' -and $h.session -eq '' -and $h.tryhard -eq '' -and -not $h.PSObject.Properties['extra'])
Check 'hotkeys: screen + quick map to the old settings' ((Get-HotkeyBinding 'screen') -eq 'Ctrl + Alt + T' -and (Get-HotkeyBinding 'quick') -eq 'F1')
Check 'hotkeys: conflict with another binding found' ((Find-HotkeyConflict 'session' 'ctrl+alt+t') -eq 'Screen' -and (Find-HotkeyConflict 'perf' 'Alt + X') -eq 'Crosshair')
Check 'hotkeys: same binding is not its own conflict' ($null -eq (Find-HotkeyConflict 'crosshair' 'Alt + X') -and $null -eq (Find-HotkeyConflict 'perf' 'Ctrl + Shift + P'))
# a hidden module never registers its key: it blocks nothing and is not named as the blocker
$oldInProd = ${function:Test-HotkeyInProduct}
function Test-HotkeyInProduct([string]$Key) { $Key -ne 'crosshair' }
Check 'hotkeys: a hidden module (crosshair) is not a conflict' ($null -eq (Find-HotkeyConflict 'perf' 'Alt + X'))
${function:Test-HotkeyInProduct} = $oldInProd
Set-HotkeyBinding 'session' 'shift + ctrl + s'; Set-HotkeyBinding 'quick' ''
Check 'hotkeys: set binding stored canonical, clearing quick disables it' ((Get-HotkeySettings).session -eq 'Ctrl + Shift + S' -and -not $s.quickMenu -and (Get-HotkeyBinding 'quick') -eq '')

# ---- session config ----
$c = New-SessionConfig $null
Check 'session config: defaults' (-not $c.on -and $c.onlyPlaying -and $c.layout -eq 'vertical' -and $c.x -eq 985 -and $c.y -eq 15 -and $c.scale -eq 100 -and $c.color -eq '#FFFFFF' -and -not $c.labels -and -not $c.loadColor -and $c.widgets.clock -and $c.widgets.timer -and -not $c.widgets.cpu)
$c = New-SessionConfig ([pscustomobject]@{ on = 'true'; onlyPlaying = 0; layout = 'HORIZONTAL'; x = 5000; y = -3; scale = 10; alpha = 999; speed = 'x'; color = '#ff0000'; widgets = @{ cpu = $true; clock = 'nope'; bogus = $true } })
Check 'session config: values clamped and cleaned' ($c.on -and -not $c.onlyPlaying -and $c.layout -eq 'horizontal' -and $c.x -eq 1000 -and $c.y -eq 0 -and $c.scale -eq 70 -and $c.alpha -eq 100 -and $c.speed -eq 4 -and $c.widgets.cpu -and $c.widgets.clock -and -not $c.widgets.PSObject.Properties['bogus'])
Check 'session config: rainbow -> Rainbow effect preset, junk / old auto colour -> white' ((New-SessionConfig @{ color = 'rainbow' }).color -eq (Get-FxRainbowSpec 4) -and (New-SessionConfig @{ color = 'blue-ish' }).color -eq '#FFFFFF' -and (New-SessionConfig @{ color = 'auto' }).color -eq '#FFFFFF' -and (New-SessionConfig 'garbage').layout -eq 'vertical')
Check 'session config: labels / colour by load switches' ((New-SessionConfig @{ labels = 'true'; loadColor = 1 }).labels -and (New-SessionConfig @{ labels = 'true'; loadColor = 1 }).loadColor -and -not (New-SessionConfig @{ labels = 'x' }).labels)

# ---- playtime ----
$now = [datetime]'2026-12-05 21:00'          # a Saturday
$raw = [pscustomobject]@{
    '2026-12-05' = [pscustomobject]@{ Fortnite = 3600; 'bad/name' = 50; Valorant = 99999 }
    '2026-12-01' = @{ Fortnite = 1800 }       # Tuesday, same week
    '2026-11-30' = @{ Fortnite = 600 }        # Monday, same week
    '2026-11-29' = @{ Fortnite = 7200 }       # Sunday, previous week
    '2025-01-01' = @{ Fortnite = 100 }        # too old
    'yesterday'  = @{ Fortnite = 100 }
    '2026-12-04' = 'junk'
}
$d = ConvertTo-PlaytimeData $raw $now
Check 'playtime: bad days, games and old entries dropped' ($d.Count -eq 4 -and -not $d.ContainsKey('2025-01-01') -and -not $d['2026-12-05'].ContainsKey('bad/name') -and $d['2026-12-05']['Valorant'] -eq 86400)
$t = Get-PlaytimeTotals $d 'Fortnite' $now
Check "playtime: today + week since Monday ($($t.Today) / $($t.Week))" ($t.Today -eq 3600 -and $t.Week -eq 6000)
Add-Playtime $d $now 'Fortnite' 2.5; Add-Playtime $d $now 'Fortnite' -5; Add-Playtime $d $now 'x\y' 10
Check 'playtime: add seconds, ignore bad input' ([int]$d['2026-12-05']['Fortnite'] -eq 3602)
foreach ($i in 1..12) { Add-Playtime $d $now "Game$i" 60 }
Check "playtime: at most $script:PlaytimeGames games a day" ($d['2026-12-05'].Count -eq $script:PlaytimeGames)
$big = @{}; foreach ($i in 0..40) { $big[$now.AddDays(-$i).ToString('yyyy-MM-dd')] = @{ Fortnite = 60 } }
Limit-PlaytimeData $big $now
Check "playtime: at most $script:PlaytimeDays days kept" ($big.Count -eq $script:PlaytimeDays -and $big.ContainsKey($now.ToString('yyyy-MM-dd')))

# ---- session tick (no real game: everything is passed in) ----
$script:Store = New-DefaultStore
$script:SessionRun.Play = $null; $script:SessionRun.Start = $null; $script:SessionRun.Last = $null; $script:SessionRun.Dirty = $false; $script:SessionRun.SavedAt = $now
Invoke-SessionTick -Now $now -Running $true -Active $false -Game 'Valorant'
Invoke-SessionTick -Now $now.AddSeconds(2) -Running $true -Active $false -Game 'Valorant'
Invoke-SessionTick -Now $now.AddSeconds(60) -Running $true -Active $false -Game 'Valorant'   # gap > 10 s: not counted
$pt = Get-PlaytimeTotals (Get-PlaytimeStore) 'Valorant' $now
Check "session tick: counts real play time only ($($pt.Today) s)" ($pt.Today -eq 2 -and $script:SessionRun.Start -eq $now -and $script:SessionRun.Game -eq 'Valorant')
Invoke-SessionTick -Now $now.AddSeconds(62) -Running $false -Active $false
Check 'session tick: game closed -> timer stops, playtime saved' ($null -eq $script:SessionRun.Start -and $null -eq $script:SessionRun.Last -and $script:Store.settings.playtime.Count -eq 1)

# ---- FPS stats ----
Reset-SessionStats
Check 'fps stats: unknown without samples' ((Get-SessionFpsStats).Avg -eq -1 -and (Get-SessionFpsStats).Low -eq -1)
foreach ($v in 100, 200, 0, [double]::NaN, 300) { Add-SessionFps $v }
$st = Get-SessionFpsStats
Check 'fps stats: average ignores bad readings, low needs 5 samples' ($st.Avg -eq 200 -and $st.Low -eq -1 -and $st.Count -eq 3)
Reset-SessionStats
foreach ($i in 1..200) { Add-SessionFps 144 $(if ($i -le 2) { 40 } else { 120 }) }
$st = Get-SessionFpsStats
Check "fps stats: 1% low = mean of the slowest 1% ($($st.Low))" ($st.Avg -eq 144 -and $st.Low -eq 40)
Reset-SessionStats

# ---- renderers (separate process, full compile like the app) ----
$rt = Join-Path $tmp 'session-render-test.ps1'
@'
param($Root, $Out)
. (Join-Path $Root 'src\core\Paths.ps1')   # Tx
$loader = [IO.File]::ReadAllText((Join-Path $Root 'src\native\Loader.ps1'))
$files = @([regex]::Matches($loader, "'(src\\[\w\\]+\.cs)'") | ForEach-Object { Join-Path $Root $_.Groups[1].Value })
Add-Type -Path $files -ReferencedAssemblies 'System.Windows.Forms','System.Drawing' -ErrorAction Stop
$r = New-Object SessionRenderer
$r.FixedNow = [datetime]'2026-12-05 21:42'; $r.BatteryTest = -1
$r.Clock = $true; $r.Clock24 = $true; $r.Timer = $true; $r.Today = $true; $r.Fps = $true
$r.SetLook('auto', 100, 100, 4); $r.SetPlaytime(600, 3600, $false)
$r.FpsNow = 144; $v = $r.PixelSize
$r.FpsNow = -1; $v2 = $r.PixelSize
$r.FpsNow = 144; $r.Horizontal = $true; $hz = $r.PixelSize
$r.SetLook('auto', 160, 100, 4); $big = $r.PixelSize
$r.SetLook('#FFFFFF', 100, 100, 4); $r.Horizontal = $false; $r.Clock = $false; $nol = $r.PixelSize.Width; $r.Labels = $true; $lab = $r.PixelSize.Width; $r.Labels = $false; $r.Clock = $true
$pic = $r.Picture(); $corner = $pic.GetPixel(0, 0).A; $solid = 0; for ($x = 0; $x -lt $pic.Width; $x += 2) { for ($y = 0; $y -lt $pic.Height; $y += 2) { if ($pic.GetPixel($x, $y).A -gt 250) { $solid++ } } }; $pic.Dispose()
$textOnly = ($corner -eq 0 -and $solid -gt 20 -and $lab -gt $nol)
$o = New-Object SessionOverlay; $o.R.FixedNow = $r.FixedNow; $o.R.Clock = $true; $o.R.Timer = $true
$bmp = $o.Snapshot(); $ok = ($bmp.Width -gt 50 -and $bmp.Height -gt 30); $bmp.Dispose(); $o.Dispose()
$q = New-Object QuickMenu
$q.SetItems([int[]]@(0, 1, 1, 0, 3, 4), [string[]]@('MODE', 'A', 'B', 'IMAGE', 'Brightness', 'Preset'), [string[]]@('', 'note', '', '', '', ''))
$first = $q.Selected; $q.Step(1); $q.Step(1); $afterHdr = $q.Selected; $q.Step(-1); $q.Step(-1); $q.Step(-1); $wrap = $q.Selected
$q.SetItem(4, $false, '0', 0.5)
$q.Selected = 4; $pg2 = $q.Page; $q.Jump(0); $back = $q.Selected; $pagesOk = ($q.PageCount -eq 2 -and $pg2 -eq 1 -and $back -eq 1)
$qb = $q.Snapshot(); $qok = ($qb.Width -ge 300 -and $qb.Height -gt 100); $qb.Dispose(); $q.Dispose()
$key = [HotkeyBox]::KeyName([Windows.Forms.Keys]::PageDown) + '|' + [HotkeyBox]::KeyName([Windows.Forms.Keys]::D7) + '|' + [HotkeyBox]::KeyName([Windows.Forms.Keys]::NumPad3)
"$($v.Height -gt $v2.Height) $($hz.Width -gt $hz.Height) $($big.Width -gt $hz.Width) $ok $first $afterHdr $wrap $qok $([SessionRenderer]::Dur(8100)) $([SessionRenderer]::Timer3(4324)) $textOnly $pagesOk $key"
'@ | Set-Content -Path $rt -Encoding UTF8
$res = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File $rt -Root $script:Root 2>&1 | Out-String).Trim()
Check "session overlay: FPS row hidden when unknown, horizontal / size, snapshot ($res)" ($res -match '^True True True True ')
Check 'quick menu: selection skips headers and wraps, snapshot renders' ($res -match '^True True True True 1 4 5 True ')
Check 'session overlay: duration formats' ($res -match ' 2h 15m 1:12:04 ')
Check 'session overlay: text only (transparent around the glyphs), labels widen it' ($res -match ' 1:12:04 True ')
Check 'quick menu: header splits pages, Jump goes back to page 1' ($res -match ' 1:12:04 \w+ True ')
Check 'hotkey box: key names' ($res -match ' PageDown\|7\|Num 3$')
