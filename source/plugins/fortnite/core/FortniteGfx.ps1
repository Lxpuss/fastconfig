# Fortnite plugin: what FastConfig WRITES into GameUserSettings.ini for a preset, "Read from Fortnite", Epic Games and the launch.
# The restore part (writing the original values back) stays in the app: src\core\FortniteRestore.ps1.

$script:WModeStripWarning = 'Windowed leaves a strip with stretched screens: use Windowed fullscreen'   # i18n: keys

function Format-Decimal($Value) { ([double]$Value).ToString('0.000000', [Globalization.CultureInfo]::InvariantCulture) }

function Build-GfxChanges($Profile) {
    $c = New-Object Collections.Generic.List[object]
    # detailed values (view distance, shadows, anti-aliasing, textures, effects, post-processing); the other keys follow gq
    $detail = @{}
    if ($script:GfxDetail) { foreach ($f in $script:GfxDetail.Keys) { $v = $Profile.PSObject.Properties[$f]; if ($v -and $null -ne $v.Value) { $detail[$script:GfxDetail[$f]] = [Math]::Max(0, [Math]::Min(3, [int]$v.Value)) } } }
    foreach ($k in $script:QualityKeys) { $q = if ($detail.ContainsKey($k)) { $detail[$k] } else { [int]$Profile.gq }; $c.Add((New-GfxChange $script:SecScal "sg.${k}Quality" $q $true)) }
    # window mode (FullscreenMode: 0 fullscreen, 1 windowed fullscreen, 2 windowed); 'keep' = untouched, existing keys only
    $wm = @{ full = 0; wfull = 1; win = 2 }[[string]$Profile.wmode]
    if ($null -ne $wm) {
        foreach ($k in 'FullscreenMode', 'LastConfirmedFullscreenMode') { $c.Add((New-GfxChange $script:SecFort $k $wm $true)) }
        if ($wm -le 1) { $c.Add((New-GfxChange $script:SecFort 'PreferredFullscreenMode' $wm $true)) }
    }
    $c.Add((New-GfxChange $script:SecScal 'sg.ResolutionQuality' (Format-Decimal $Profile.g3d) $false))
    $c.Add((New-GfxChange $script:SecFort 'FrameRateLimit' (Format-Decimal $Profile.gfps) $false))
    $c.Add((New-GfxChange $script:SecFort 'bUseVSync' $(if ($Profile.gvs) { 'True' } else { 'False' }) $false))   # i18n-ok
    # motion blur: 'keep' = untouched; written only if the key already exists in the user's file
    $mb = [string]$Profile.mblur
    if ($mb -eq 'on' -or $mb -eq 'off') { $c.Add((New-GfxChange $script:SecFort 'bMotionBlur' $(if ($mb -eq 'on') { 'True' } else { 'False' }) $true)) }   # i18n-ok
    # the renderer is NOT part of a preset any more (0.9.4): it is the Fortnite profile's own choice (TryhardService.ps1,
    # Sync-RendererChoice), so Activate and Back to normal never touch it
    if ($Profile.res -match '^(\d+)x(\d+)$') {
        $w = $Matches[1]; $h = $Matches[2]
        foreach ($k in 'ResolutionSizeX', 'LastUserConfirmedResolutionSizeX') { $c.Add((New-GfxChange '*' $k $w $true)) }
        foreach ($k in 'ResolutionSizeY', 'LastUserConfirmedResolutionSizeY') { $c.Add((New-GfxChange '*' $k $h $true)) }
        foreach ($k in 'DesiredScreenWidth', 'LastUserConfirmedDesiredScreenWidth') { $c.Add((New-GfxChange '*' $k $w $true)) }
        foreach ($k in 'DesiredScreenHeight', 'LastUserConfirmedDesiredScreenHeight') { $c.Add((New-GfxChange '*' $k $h $true)) }
    }
    $parts = Get-GfxPartFilter $Profile
    if ($null -ne $parts) { return @($c.ToArray() | Where-Object { $parts -contains (Get-GfxKeyPart ([string]$_.key)) }) }
    return $c.ToArray()
}

# Which part (module) owns each Fortnite key (0.9.1.1 split of the graphics page). A part writes ONLY its own keys.
$script:GfxKeyPart = @{
    'sg.ShadingQuality' = 'gfxquality'; 'sg.GlobalIlluminationQuality' = 'gfxquality'; 'sg.ReflectionQuality' = 'gfxquality'; 'sg.LandscapeQuality' = 'gfxquality'
    'sg.ViewDistanceQuality' = 'gfxview'; 'sg.ShadowQuality' = 'gfxshadows'; 'sg.AntiAliasingQuality' = 'gfxaa'; 'sg.TextureQuality' = 'gfxtextures'
    'sg.EffectsQuality' = 'gfxeffects'; 'sg.PostProcessQuality' = 'gfxpost'; 'sg.FoliageQuality' = 'gfxfoliage'
    'sg.ResolutionQuality' = 'gfxresolution'; 'FrameRateLimit' = 'gfxfps'; 'bUseVSync' = 'gfxvsync'; 'bMotionBlur' = 'gfxblur'; 'PreferredFeatureLevel' = 'gfxrenderer'
}

function Get-GfxKeyPart([string]$Key) {
    if ($script:GfxKeyPart.ContainsKey($Key)) { return $script:GfxKeyPart[$Key] }
    return 'gfxwindow'   # window mode and the game's own resolution keys
}

# The parts a preset applies: $null = every part (no list: older presets, or a list left empty while the Graphics part is on).
# The parts hold the same list as the module switches (src\core\SplitModules.ps1); Get-HeartedProfile removes the un-hearted ones.
function Get-GfxPartFilter($Profile) {
    if (-not $Profile -or -not $Profile.PSObject.Properties['gfxParts'] -or $null -eq $Profile.gfxParts) { return $null }
    $l = @($Profile.gfxParts | Where-Object { $_ })
    if ($l.Count -eq 0) { return $null }
    return $l
}

# Valeurs d'origine des cles qu'on s'apprete a modifier (null si la cle n'existe pas).
function Get-GfxSnapshot($Changes) {
    $lines = Read-IniLines $script:App.IniPath
    @($Changes | ForEach-Object { [pscustomobject]@{ section = $_.section; key = $_.key; value = (Get-GfxOriginalValue $lines $_) } })
}

# '' or the warning for a stretched preset while the running game really is in exclusive fullscreen (Get-GameWindowKind,
# TryhardService.ps1: its window, not only its file): it then keeps its own size and the stretch does not show properly.
# Game closed or not sure: nothing is said (Activate writes Windowed Fullscreen in the file anyway).
function Get-ExclusiveNotice($Profile) {
    try {
        if (-not (Test-ProfileStretchApplied $Profile)) { return '' }
        if ((Get-Command Test-GameFeature -ErrorAction SilentlyContinue) -and -not (Test-GameFeature 'graphics')) { return '' }
        if ((Get-GameWindowKind) -ne 'exclusive') { return '' }
        return (Tx 'Fortnite is in exclusive fullscreen. In the game: Video > Window mode > Windowed Fullscreen.')
    } catch { return '' }
}

# '' or the warning line. -Applied: only when the preset will really stretch AND write the Fortnite settings (Home hint).
function Get-WModeWarning($P, [switch]$Applied) {
    if (-not $P -or -not $P.PSObject.Properties['wmode'] -or [string]$P.wmode -ne 'win' -or -not $P.res) { return '' }
    if ($Applied -and (-not (Test-ProfileStretchApplied $P) -or -not [bool]$P.mGfx)) { return '' }
    return (Tx $script:WModeStripWarning)
}

function Read-GfxSettings {
    if (-not (Test-Path -LiteralPath $script:App.IniPath)) { return $null }
    $lines = Read-IniLines $script:App.IniPath
    $num = { param($s, $d) $v = 0.0; if ([double]::TryParse([string]$s, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { $v } else { $d } }
    [pscustomobject]@{
        q    = [int](& $num $(if ($null -ne (Get-IniValue $lines $script:SecScal 'sg.ShadingQuality')) { Get-IniValue $lines $script:SecScal 'sg.ShadingQuality' } else { Get-IniValue $lines $script:SecScal 'sg.ViewDistanceQuality' }) 3)   # overall: a key that only follows the quality
        r3d  = [int](& $num (Get-IniValue $lines $script:SecScal 'sg.ResolutionQuality') 100)
        fps  = [int](& $num (Get-IniValue $lines $script:SecFort 'FrameRateLimit') 0)
        vs   = ((Get-IniValue $lines $script:SecFort 'bUseVSync') -ieq 'True')
        rend = [string](Get-IniValue $lines $script:SecRhi 'PreferredFeatureLevel')
        mblur = $(switch ([string](Get-IniValue $lines $script:SecFort 'bMotionBlur')) { 'True' { 'on' } 'False' { 'off' } default { 'keep' } })
        view   = [int](& $num (Get-IniValue $lines $script:SecScal 'sg.ViewDistanceQuality') 3)
        shadow = [int](& $num (Get-IniValue $lines $script:SecScal 'sg.ShadowQuality') 3)
        aa     = [int](& $num (Get-IniValue $lines $script:SecScal 'sg.AntiAliasingQuality') 3)
        tex    = [int](& $num (Get-IniValue $lines $script:SecScal 'sg.TextureQuality') 3)
        fx     = [int](& $num (Get-IniValue $lines $script:SecScal 'sg.EffectsQuality') 3)
        post   = [int](& $num (Get-IniValue $lines $script:SecScal 'sg.PostProcessQuality') 3)
        foliage = [int](& $num (Get-IniValue $lines $script:SecScal 'sg.FoliageQuality') 3)
        wmode  = $(switch ([string](Get-IniValue $lines $script:SecFort 'FullscreenMode')) { '0' { 'full' } '1' { 'wfull' } '2' { 'win' } default { 'keep' } })
    }
}

# Copies the game's current settings (Read-GfxSettings) into a preset, every value clamped. Used by 'Read from Fortnite'
# (Invoke-ReadGfxFromGame, the Presets editor page; the Game page Repair calls it). Returns the preset, or $null.
function Set-ProfileFromGfx($P, $G) {
    if ($null -eq $P -or $null -eq $G) { return $null }
    $set = { param($n, $v) if ($P.PSObject.Properties[$n]) { $P.$n = $v } else { $P | Add-Member -NotePropertyName $n -NotePropertyValue $v -Force } }
    & $set 'gq' ([int][Math]::Max(0, [Math]::Min(3, [int]$G.q)))
    & $set 'g3d' ([int][Math]::Max(50, [Math]::Min(100, [int]$G.r3d)))
    & $set 'gfps' ([int][Math]::Max(0, [Math]::Min(1000, [int]$G.fps)))
    & $set 'gvs' ([bool]$G.vs)
    & $set 'rend' $(if ($script:RendValues -contains [string]$G.rend) { [string]$G.rend } else { '' })
    if ($G.PSObject.Properties['mblur'] -and @('keep', 'on', 'off') -contains [string]$G.mblur) { & $set 'mblur' ([string]$G.mblur) }
    foreach ($m in @(@('gView', 'view'), @('gShadow', 'shadow'), @('gAA', 'aa'), @('gTex', 'tex'), @('gFx', 'fx'), @('gPost', 'post'), @('gFoliage', 'foliage'))) {
        if ($G.PSObject.Properties[$m[1]]) { & $set $m[0] ([int][Math]::Max(0, [Math]::Min(3, [int]$G.($m[1])))) }
    }
    if ($G.PSObject.Properties['wmode'] -and $script:WModeValues -contains [string]$G.wmode) { & $set 'wmode' ([string]$G.wmode) }
    return $P
}

# $true when the Epic Games Launcher is installed (its link handler is registered, or its exe is there). Without it the
# Fortnite link would open Windows' own "Get an app to open this link" dialog: nothing is launched then. Read-only, cached 30 s.
$script:EpicInstalledCache = $null; $script:EpicInstalledAt = 0

# The launcher .exe: inside the folder the player chose (settings.epicPath), else the usual places. '' = not found.
function Find-EpicLauncherFolder([string]$Folder = '') {
    $subs = 'Launcher', 'Launcher\Portal\Binaries\Win64', 'Launcher\Portal\Binaries\Win32', 'Portal\Binaries\Win64', 'Portal\Binaries\Win32', 'Binaries\Win64', ''   # i18n-ok (paths)
    $roots = if ($Folder) { @($Folder) } else { @("$env:LOCALAPPDATA\Epic Games", "${env:ProgramFiles(x86)}\Epic Games", "$env:ProgramFiles\Epic Games") }   # i18n-ok (LOCALAPPDATA: the new launcher)
    foreach ($r in $roots) {
        if (-not $r) { continue }
        foreach ($s in $subs) {
            $d = if ($s) { Join-Path $r $s } else { $r }
            try { if (Test-Path -LiteralPath (Join-Path $d 'EpicGamesLauncher.exe') -PathType Leaf) { return $r } } catch { }
        }
    }
    return ''
}

function Test-EpicInstalled {
    if ($env:TRYHARD_EPIC_INSTALLED) { return ($env:TRYHARD_EPIC_INSTALLED -eq '1') }   # tests / QA
    if ($null -ne $script:EpicInstalledCache -and ([Environment]::TickCount - $script:EpicInstalledAt) -lt 30000) { return $script:EpicInstalledCache }
    $ok = $false
    try {
        foreach ($k in 'HKCU:\Software\Classes\com.epicgames.launcher', 'HKLM:\Software\Classes\com.epicgames.launcher') { if (Test-Path -LiteralPath $k) { $ok = $true; break } }
        if (-not $ok -and $script:Store -and [string]$script:Store.settings.epicPath) { $ok = [bool](Find-EpicLauncherFolder ([string]$script:Store.settings.epicPath)) }
        if (-not $ok) {
            foreach ($e in @("$env:LOCALAPPDATA\Epic Games\Launcher\EpicGamesLauncher.exe", "${env:ProgramFiles(x86)}\Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe", "${env:ProgramFiles(x86)}\Epic Games\Launcher\Portal\Binaries\Win32\EpicGamesLauncher.exe", "$env:ProgramFiles\Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe")) {   # i18n-ok (paths)
                if ($e -and (Test-Path -LiteralPath $e)) { $ok = $true; break }
            }
        }
    } catch { $ok = $true }   # unsure: do not block the launch
    $script:EpicInstalledCache = $ok; $script:EpicInstalledAt = [Environment]::TickCount
    return $ok
}

function Start-FortniteGame {
    if (-not (Test-EpicInstalled)) { Write-Log WARN 'Launch skipped: Epic Games Launcher not found'; return $false }
    if (Get-Command Sync-RendererChoice -ErrorAction SilentlyContinue) { [void](Sync-RendererChoice -Now) }   # the chosen rendering mode is in the file before the game reads it
    try { Start-Process $script:App.FortniteUri; return $true }
    catch { Write-Log WARN "Could not launch Fortnite: $($_.Exception.Message)"; return $false }
}
