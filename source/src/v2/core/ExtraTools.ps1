# Extra tools: things FastConfig can use but does NOT ship, never downloads and never installs. One shared table,
# shown in Utilities (Extra tools page), on the Controller page, in Settings and in the prompt that opens when a
# feature needs one that is missing (src\app\ExtraToolsPage.ps1).
#   Id        short key ('ds4windows', 'equalizerapo', ...)
#   Group     'Controller' | 'Audio' | 'Video'
#   Name      what the player knows it as
#   For       which FastConfig feature it helps ('Stick drift', 'Bass boost', 'Video in Decor')
#   What      one honest sentence: what it does (and what it does NOT)
#   Steps     what to install / do, in order
#   Caveat    per device / per setup limits
#   Risks     what can go wrong
#   Price     'Free' | 'Free, open source' | 'Paid, free trial' ...
#   Url       the download page (https only, host listed in $script:ExtraToolHosts); opened ONLY by the player's click
#   Detect    where an installed copy shows up: @{ Paths = @(...); Keys = @(...); Func = 'Find-DecorFfmpeg' }
# Detection only looks at the disk / registry (read-only). State: 'Installed' | 'Not found' (a portable copy kept in an
# unusual folder can be missed: the page says so).

$script:ExtraToolHosts = @('ds4-windows.com', 'github.com', 'www.rewasd.com', 'store.steampowered.com', 'sourceforge.net', 'ffmpeg.org')

# Equalizer APO config lines: typed as they are in every language, so they are not part of the translated step.
$script:ExtraToolApoLines = @('Preamp: -4 dB', 'Filter: ON LS Fc 100 Hz Gain 6 dB')   # i18n-ok

$script:ExtraTools = @(
    [pscustomobject]@{
        Id = 'ds4windows'; Group = 'Controller'; Name = 'DS4Windows'
        For = 'Stick drift (PlayStation pads, many others)'   # i18n: keys
        What = 'Makes a PlayStation controller look like an Xbox one to Windows and lets you set a dead zone, anti-dead zone and curve per stick BEFORE the game sees the pad. This is the fix that really changes what Fortnite receives.'   # i18n: keys
        Steps = @('Open the download page and download the latest release (zip).', 'Unzip it to its own folder, for example Documents\DS4Windows.', 'Run DS4Windows.exe, follow its driver step (it installs ViGEmBus), connect the pad.', 'In Profiles set the dead zone for the drifting stick, save, and keep it running while you play.')   # i18n: keys
        Caveat = 'Works per controller. Xbox pads do not need it for the Xbox layout but can still use its dead zone profile. Only one tool at a time should own the pad (close Steam Input for that game).'   # i18n: keys
        Risks = 'Installs a virtual controller driver (ViGEmBus). Input-changing software runs between the pad and the game: Easy Anti-Cheat has not objected to the usual dead-zone use, but nobody can promise it. Your own risk. If it misbehaves, uninstall the driver from Windows Settings > Apps.'   # i18n: keys
        Price = 'Free, open source'   # i18n: keys#price
        Url = 'https://ds4-windows.com/'
        Detect = @{ Paths = @('%APPDATA%\DS4Windows\Profiles.xml', '%LOCALAPPDATA%\DS4Windows\Profiles.xml', '%ProgramFiles%\DS4Windows\DS4Windows.exe', '%USERPROFILE%\Documents\DS4Windows\DS4Windows.exe'); Keys = @() }
    }
    [pscustomobject]@{
        Id = 'hidhide'; Group = 'Controller'; Name = 'HidHide'
        For = 'Stick drift (hides the raw pad so only the fixed one is seen)'   # i18n: keys
        What = 'Hides your real controller from games, so the game only sees the corrected virtual pad made by DS4Windows or reWASD. Without it you can get double input.'   # i18n: keys
        Steps = @('Open the download page and download the latest installer.', 'Run it (administrator rights, a restart is asked).', 'Open HidHide Configuration Client: add your fix tool (for example DS4Windows.exe) to Applications, tick your real controller under Devices, switch hiding on.')   # i18n: keys
        Caveat = 'Needed only together with a fix tool. A wrong setting can make the pad vanish for every game: switch hiding off in its client to get it back.'   # i18n: keys
        Risks = 'Installs a system driver. If the pad is hidden by mistake nothing works until you switch hiding off. Uninstall from Windows Settings > Apps.'   # i18n: keys
        Price = 'Free, open source'   # i18n: keys#price
        Url = 'https://github.com/nefarius/HidHide/releases'
        Detect = @{ Paths = @('%ProgramFiles%\Nefarius Software Solutions\HidHide\x64\HidHideCLI.exe', '%ProgramFiles%\Nefarius Software Solutions\HidHide\HidHideClient.exe'); Keys = @() }   # i18n-ok
    }
    [pscustomobject]@{
        Id = 'rewasd'; Group = 'Controller'; Name = 'reWASD'
        For = 'Stick drift (any pad), button remapping'   # i18n: keys
        What = 'A paid remapper with dead zone, curves and button remapping for most controllers, in a more polished interface than DS4Windows.'   # i18n: keys
        Steps = @('Open the download page and download the installer.', 'Install it (administrator rights, a restart is asked).', 'Create a config for your pad, set the stick dead zone and apply it.')   # i18n: keys
        Caveat = 'Paid after the trial. Same one-tool-at-a-time rule as DS4Windows.'   # i18n: keys
        Risks = 'Installs a driver. Input-changing software and anti-cheat: your own risk. Paid licence.'   # i18n: keys
        Price = 'Paid, free trial'   # i18n: keys#price
        Url = 'https://www.rewasd.com/'
        Detect = @{ Paths = @('%ProgramFiles%\reWASD\reWASD.exe', '%ProgramFiles(x86)%\reWASD\reWASD.exe'); Keys = @() }
    }
    [pscustomobject]@{
        Id = 'steaminput'; Group = 'Controller'; Name = 'Steam Input'
        For = 'Stick drift (pad settings per game, no extra driver)'   # i18n: keys
        What = 'Part of Steam. Add Fortnite as a non-Steam game, then Steam Input can apply a dead zone and curve to your pad, whatever the pad brand.'   # i18n: keys
        Steps = @('Install Steam (open the download page) and sign in.', 'Games > Add a Non-Steam Game > pick Fortnite (or the Epic launcher).', 'Open the game''s controller settings in Steam, set the dead zone, and start the game from Steam.')   # i18n: keys
        Caveat = 'Works only when the game is started through Steam. Turn Steam Input off for the game when you use DS4Windows or reWASD instead.'   # i18n: keys
        Risks = 'Steam must run while you play. Input-changing software and anti-cheat: your own risk.'   # i18n: keys
        Price = 'Free'   # i18n: keys#price
        Url = 'https://store.steampowered.com/about/'
        Detect = @{ Paths = @('%ProgramFiles(x86)%\Steam\steam.exe', '%ProgramFiles%\Steam\steam.exe'); Keys = @('HKCU:\Software\Valve\Steam|SteamPath') }
    }
    [pscustomobject]@{
        Id = 'equalizerapo'; Group = 'Audio'; Name = 'Equalizer APO'
        For = 'Bass boost / equalizer for all sound'   # i18n: keys
        What = 'A free system-wide equalizer: it processes the sound of the audio device you choose, for every app. This is how you get a bass boost on headphones or speakers. FastConfig itself cannot change a game''s sound.'   # i18n: keys
        Steps = @('Open the download page and download the installer.', 'Run it, and in its Configurator tick ONLY the device you want to boost (your headset or speakers), then restart Windows.', 'Install Peace (below) for an easy equalizer, or edit config.txt: {0}, then {1}.')   # i18n: keys
        Caveat = 'Works per device: tick the right one in the Configurator, and again when you plug a new headset. Bluetooth headsets in hands-free mode and some USB headsets with their own driver are not processed.'   # i18n: keys
        Risks = 'A system-wide audio driver (an audio processing object). A wrong device or a too high boost can distort or silence that device; lower the gain or untick it in the Configurator. It can be uninstalled at any time from Windows Settings > Apps, which puts the sound back to normal. Some online game anti-cheats object to audio hooks: Fortnite is not known to, but it is your own risk.'   # i18n: keys
        Price = 'Free, open source'   # i18n: keys#price
        Url = 'https://sourceforge.net/projects/equalizerapo/'
        Detect = @{ Paths = @('%ProgramFiles%\EqualizerAPO\Configurator.exe', '%ProgramFiles%\EqualizerAPO\config\config.txt'); Keys = @('HKLM:\SOFTWARE\EqualizerAPO|InstallPath') }
    }
    [pscustomobject]@{
        Id = 'peace'; Group = 'Audio'; Name = 'Peace GUI'
        For = 'Bass boost: easy sliders on top of Equalizer APO'   # i18n: keys
        What = 'A friendly equalizer window for Equalizer APO: bass, treble, presets, per-band sliders. It does nothing without Equalizer APO.'   # i18n: keys
        Steps = @('Install Equalizer APO first.', 'Open the download page and download Peace.', 'Run the installer, point it at the Equalizer APO folder, open Peace and raise the low bands (60 to 150 Hz) a little at a time.')   # i18n: keys
        Caveat = 'Needs Equalizer APO. Same device rule: it only affects devices ticked in the Equalizer APO Configurator.'   # i18n: keys
        Risks = 'Only a settings window on top of Equalizer APO; the risks are those of Equalizer APO. Remove it from Windows Settings > Apps.'   # i18n: keys
        Price = 'Free, open source'   # i18n: keys#price
        Url = 'https://sourceforge.net/projects/peace-equalizer-apo-extension/'
        Detect = @{ Paths = @('%ProgramFiles%\EqualizerAPO\config\Peace.exe', '%ProgramFiles%\EqualizerAPO\config\peace.txt', '%ProgramFiles%\EqualizerAPO\Peace.exe'); Keys = @() }
    }
    [pscustomobject]@{
        Id = 'ffmpeg'; Group = 'Video'; Name = 'ffmpeg'
        For = 'Videos (MP4, WebM, WMV...) in Decor'   # i18n: keys
        What = 'The video decoder FastConfig uses to turn a short video into a looping picture for Decor. GIF and picture files do not need it.'   # i18n: keys
        Steps = @('Open the download page and get a Windows build (or run: winget install Gyan.FFmpeg).', 'Unzip it somewhere (or let winget install it), then restart FastConfig. FastConfig also finds ffmpeg.exe when you put it in its data folder under tools.')   # i18n: keys
        Caveat = 'Videos are shortened (10 s at most), shrunk and shown without sound.'   # i18n: keys
        Risks = 'A normal command-line program, no driver. Download it only from the page linked here or from winget.'   # i18n: keys
        Price = 'Free, open source'   # i18n: keys#price
        Url = 'https://ffmpeg.org/download.html'
        Detect = @{ Paths = @(); Keys = @(); Func = 'Find-DecorFfmpeg' }
    }
)

$script:ExtraToolsOpened = @()      # ids whose page was opened (tests count; the browser itself is only started on a real click)
$script:ExtraToolsFakePaths = $null # tests: hashtable path -> $true, replaces the disk / registry lookups

function Get-ExtraTools([string]$Group = '') { @($script:ExtraTools | Where-Object { -not $Group -or $_.Group -eq $Group }) }
function Get-ExtraTool([string]$Id) { @($script:ExtraTools | Where-Object { $_.Id -eq $Id })[0] }
function Get-ExtraToolGroups { @($script:ExtraTools | ForEach-Object { $_.Group } | Select-Object -Unique) }

function Test-ExtraToolPath([string]$Spec) {
    if (-not $Spec) { return $false }
    if ($null -ne $script:ExtraToolsFakePaths) { return [bool]$script:ExtraToolsFakePaths[$Spec] }
    try {
        if ($Spec -match '^HK(LM|CU):') {
            $parts = $Spec -split '\|', 2
            $v = Get-ItemProperty -Path $parts[0] -Name $parts[1] -ErrorAction Stop
            $x = [string]$v.($parts[1])
            return [bool]($x -and (Test-Path -LiteralPath $x))
        }
        $p = [Environment]::ExpandEnvironmentVariables($Spec)
        return (Test-Path -LiteralPath $p)
    } catch { return $false }
}

# State of one tool: Id / State ('Installed' | 'Not found') / Detail.
function Get-ExtraToolState([string]$Id) {
    $t = Get-ExtraTool $Id
    if (-not $t) { return [pscustomobject]@{ Id = $Id; State = 'Not found'; Detail = (Tx 'Unknown tool') } }   # i18n-ok
    $hit = $null
    foreach ($p in @($t.Detect.Paths) + @($t.Detect.Keys)) { if ($p -and (Test-ExtraToolPath $p)) { $hit = $p; break } }
    if (-not $hit -and $t.Detect.Func -and (Get-Command $t.Detect.Func -ErrorAction SilentlyContinue)) {
        if ($null -ne $script:ExtraToolsFakePaths) { if ($script:ExtraToolsFakePaths[[string]$t.Detect.Func]) { $hit = $t.Detect.Func } }
        else { try { $r = & $t.Detect.Func; if ($r) { $hit = [string]$r } } catch { } }
    }
    if ($hit) { return [pscustomobject]@{ Id = $Id; State = 'Installed'; Detail = [Environment]::ExpandEnvironmentVariables($hit) } }   # i18n-ok
    [pscustomobject]@{ Id = $Id; State = 'Not found'; Detail = (Tx 'Not found in the usual places (a portable copy elsewhere is not seen).') }   # i18n-ok
}
function Test-ExtraToolInstalled([string]$Id) { (Get-ExtraToolState $Id).State -eq 'Installed' }

# The tool a feature needs: any of the group's tools counts for 'any' groups (a drift fixer = DS4Windows OR reWASD OR Steam).
$script:ExtraNeeds = @{
    'drift'  = @{ Any = @('ds4windows', 'rewasd', 'steaminput'); Show = 'ds4windows' }
    'bass'   = @{ Any = @('equalizerapo'); Show = 'equalizerapo' }
    'video'  = @{ Any = @('ffmpeg'); Show = 'ffmpeg' }
}
# $null when the need is met, else the tool to show in the prompt.
function Get-ExtraToolMissing([string]$Need) {
    $n = $script:ExtraNeeds[$Need]; if (-not $n) { return $null }
    foreach ($id in $n.Any) { if (Test-ExtraToolInstalled $id) { return $null } }
    return (Get-ExtraTool $n.Show)
}

# Is this the table's own https address (nothing else is ever opened)?
function Test-ExtraToolUrl([string]$Url) {
    $u = $null
    if (-not [Uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$u)) { return $false }
    return ($u.Scheme -eq 'https' -and ($script:ExtraToolHosts -contains $u.Host) -and @($script:ExtraTools | Where-Object { $_.Url -eq $Url }).Count -gt 0)
}

# Opens the tool's download page in the browser. ONLY called from a click. Never downloads, never runs anything.
function Open-ExtraToolPage([string]$Id) {
    $t = Get-ExtraTool $Id
    if (-not $t -or -not (Test-ExtraToolUrl $t.Url)) { return $false }
    $script:ExtraToolsOpened += $Id
    if ($script:Headless) { return $true }   # tests / -Shots: the browser is never started
    try { Start-Process -FilePath $t.Url | Out-Null; Write-Log INFO "Extra tools: opened the page of $($t.Name)"; return $true }
    catch { Write-Log WARN "Extra tools: could not open $($t.Url): $($_.Exception.Message)"; return $false }
}

# One install step as shown.
function Get-ExtraToolStepText([string]$Step) { Tx $Step $script:ExtraToolApoLines[0] $script:ExtraToolApoLines[1] }
# Plain text of a tool (Copy, tests, tooltips).
function Get-ExtraToolText($T) {
    $n = 0
    $steps = (@($T.Steps) | ForEach-Object { $n++; "  $n. $(Get-ExtraToolStepText $_)" }) -join "`n"
    @("$($T.Name) ($(Tx $T.Price -C price))", (Tx 'What it does: {0}' (Tx $T.What)), (Tx 'Install:'), $steps, (Tx 'Per device: {0}' (Tx $T.Caveat)), (Tx 'Risks: {0}' (Tx $T.Risks))) -join "`n"
}
