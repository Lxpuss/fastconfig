# Fortnite graphics settings (GameUserSettings.ini).
#
# Principe : on decrit les modifications sous forme de "changements" (section, cle, valeur).
#   - Build-GfxChanges   : profil -> liste de changements
#   - Get-GfxSnapshot    : memorise les valeurs d'origine de ces cles
#   - Invoke-GfxApply    : ecrit les changements (en fermant/relancant le jeu SEULEMENT si necessaire)
# Fortnite relit son fichier uniquement au lancement et le reecrit a la fermeture :
# modifier le fichier pendant que le jeu tourne ne sert a rien (il l'ecraserait).

$script:SecScal = 'ScalabilityGroups'
$script:SecFort = '/Script/FortniteGame.FortGameUserSettings'
$script:SecRhi  = 'D3DRHIPreference'
# In-game resolution keys: the only ones restored on "back to normal".
$script:GfxResKeys = @('ResolutionSizeX', 'ResolutionSizeY', 'LastUserConfirmedResolutionSizeX', 'LastUserConfirmedResolutionSizeY',
    'DesiredScreenWidth', 'DesiredScreenHeight', 'LastUserConfirmedDesiredScreenWidth', 'LastUserConfirmedDesiredScreenHeight')
# Window mode keys: restored on "back to normal" too (FastConfig may set Windowed fullscreen for a stretched screen).
$script:GfxWinKeys = @('FullscreenMode', 'LastConfirmedFullscreenMode', 'PreferredFullscreenMode')
$script:GfxRestoreKeys = @($script:GfxResKeys + $script:GfxWinKeys)
$script:QualityKeys = @('ViewDistance', 'Shadow', 'AntiAliasing', 'Texture', 'Effects', 'PostProcess', 'Foliage', 'Shading', 'GlobalIllumination', 'Reflection', 'Landscape')   # i18n-ok

# section '*' = n'importe quelle section ; only = ne jamais creer la cle si elle n'existe pas
function New-GfxChange([string]$Section, [string]$Key, $Value, [bool]$Only) {
    [pscustomobject]@{ section = $Section; key = $Key; value = [string]$Value; only = $Only }
}

function Get-GfxValue($Lines, $Change) {
    if ($Change.section -eq '*') { return (Get-IniAnyValue $Lines $Change.key) }
    return (Get-IniValue $Lines $Change.section $Change.key)
}

function Test-ValueEqual($A, $B) {
    $x = 0.0; $y = 0.0; $st = [Globalization.NumberStyles]::Float; $inv = [Globalization.CultureInfo]::InvariantCulture
    if ([double]::TryParse([string]$A, $st, $inv, [ref]$x) -and [double]::TryParse([string]$B, $st, $inv, [ref]$y)) { return ($x -eq $y) }
    return ([string]$A -ieq [string]$B)
}

function Test-GfxChangeDiffers($Lines, $Change) {
    $cur = Get-GfxValue $Lines $Change
    if ($null -eq $cur) { return (-not $Change.only) }
    return (-not (Test-ValueEqual $cur $Change.value))
}

function Set-GfxChange($Lines, $Change) {
    if ($Change.section -eq '*') { Set-IniAnywhere $Lines $Change.key $Change.value }
    else { Set-IniValue $Lines $Change.section $Change.key $Change.value $Change.only }
}

# The value to remember before a change. No renderer line = Fortnite's default (DirectX 12): remembered as such, so that
# Back to normal can undo a line FastConfig created.
function Get-GfxOriginalValue($Lines, $Change) {
    $v = Get-GfxValue $Lines $Change
    if ($null -eq $v -and [string]$Change.key -eq 'PreferredFeatureLevel' -and -not $Change.only) { return 'sm6' }
    return $v
}

# "Back to normal" puts back EVERY value the snapshot holds (resolution, window mode, quality, FPS limit, V-Sync, motion blur,
# renderer...): the snapshot is taken from the file before each apply (Update-GfxSnapshot) and keeps the originals.
# -All is kept for older callers (it is the same now). -ResolutionOnly = the in-game resolution / window mode keys only
# (a preset without a resolution while Tryhard stays on: Get-ProfileGfxChanges).
# The renderer is never put back by Back to normal (it is the player's choice, not part of Activate): only an entry
# marked 'reset' goes back (emergency reset, Reset-RendererChoice).
function Get-GfxRestoreChanges($Snapshot, [switch]$All, [switch]$ResolutionOnly) {
    # tolerant: entries without a key / section (damaged or very old data) are skipped
    @(@($Snapshot) | Where-Object { $_ -and $_.PSObject -and $_.key -and $_.section -and $null -ne $_.value -and ([string]$_.key -ne 'PreferredFeatureLevel' -or ($_.PSObject.Properties['reset'] -and $_.reset)) -and (-not $ResolutionOnly -or $script:GfxRestoreKeys -contains [string]$_.key) } | ForEach-Object { New-GfxChange ([string]$_.section) ([string]$_.key) ([string]$_.value) ($_.section -eq '*') })
}

# Exclusive fullscreen (FullscreenMode=0) at a size that is not the desktop's makes Windows switch the display every time
# the game is clicked. Whatever is written back must not leave the game like that: the window mode becomes Windowed
# fullscreen instead. $Desktop = 'WxH' ('' = unknown: the list is returned as it is).
function Protect-GfxRestore($Changes, [string]$Desktop) {
    $c = @(@($Changes) | Where-Object { $_ })
    if (-not $c.Count -or $Desktop -notmatch '^(\d{3,5})x(\d{3,5})$') { return $c }
    $dw = $Matches[1]; $dh = $Matches[2]
    if (-not (Test-Path -LiteralPath $script:App.IniPath)) { return $c }
    $lines = Read-IniLines $script:App.IniPath
    $after = { param($Key) $x = @($c | Where-Object { $_.key -eq $Key })[0]; if ($x) { [string]$x.value } else { [string](Get-IniAnyValue $lines $Key) } }
    $w = & $after 'ResolutionSizeX'; $h = & $after 'ResolutionSizeY'
    if ((& $after 'FullscreenMode') -ne '0' -or -not $w -or -not $h -or ($w -eq $dw -and $h -eq $dh)) { return $c }
    return @($c | Where-Object { $script:GfxWinKeys -notcontains [string]$_.key }) + @($script:GfxWinKeys | ForEach-Object { New-GfxChange $script:SecFort $_ 1 $true })
}

# --- Window mode with a stretched screen ---
# Windowed (FullscreenMode=2) on a stretched 4:3 screen leaves a strip of desktop (window 1456x1080 at -8,-8):
# a preset that applies a stretched resolution with the window mode on 'keep' uses Windowed fullscreen at activation.
# So does 'full': exclusive fullscreen at a stretched size switches the display on every click once the desktop is back.
# An explicit Windowed is kept and gets one warning line in the UI.
function Test-ProfileStretchApplied($P) { return [bool]($P -and $P.res -and ($null -eq $P.mStretch -or [bool]$P.mStretch)) }
function Get-EffectiveWMode($P) {
    $wm = if ($P -and $P.PSObject.Properties['wmode']) { [string]$P.wmode } else { '' }
    if ((-not $wm -or $wm -eq 'keep' -or $wm -eq 'full') -and (Test-ProfileStretchApplied $P)) { return 'wfull' }
    if (-not $wm) { return 'keep' }
    return $wm
}

# --- Fortnite follows a stretched screen (Graphics part on or off: TryhardService.ps1 Sync-FortniteStretch) ---
# Every key needed so the game opens full screen at the screen's size (existing keys only). Mode: 1 windowed fullscreen
# (never 0), -1 = window mode left alone (the player chose Windowed for this preset).
function Get-StretchGameChanges([string]$Res, [int]$Mode = 1) {
    if ($Mode -eq 0) { $Mode = 1 }
    if ($Res -notmatch '^(\d{3,5})x(\d{3,5})$') { return @() }
    $w = $Matches[1]; $h = $Matches[2]
    $c = New-Object Collections.Generic.List[object]
    foreach ($k in $script:GfxResKeys) { $c.Add((New-GfxChange '*' $k $(if ($k -match '(X|Width)$') { $w } else { $h }) $true)) }
    if ($Mode -ge 0) { foreach ($k in $script:GfxWinKeys) { $c.Add((New-GfxChange $script:SecFort $k $Mode $true)) } }
    return $c.ToArray()
}

# --- Processus du jeu ---
function Test-FortniteRunning { if ('ProcCache' -as [type]) { return [ProcCache]::Running([string]$script:App.FortniteProc) }; @(Get-Process -Name $script:App.FortniteProc -ErrorAction SilentlyContinue).Count -gt 0 }

function Stop-FortniteGame {
    $p = @(Get-Process -Name $script:App.FortniteProc -ErrorAction SilentlyContinue)
    if ($p.Count -gt 0) { $p | Stop-Process -Force; $p | Wait-Process -Timeout 15 -ErrorAction SilentlyContinue }
}

# Ecrit les changements. Ne touche au jeu que si au moins une valeur change vraiment.
#   $ConfirmRestart : scriptblock -> $true si on a le droit de fermer/relancer Fortnite (refus par defaut).
# Returns: Ok, Changed, Relaunched, Declined (game open, restart refused: nothing written), Message
function Invoke-GfxApply($Changes, [scriptblock]$ConfirmRestart = $null) {
    $out = [pscustomobject]@{ Ok = $false; Changed = $false; Relaunched = $false; Declined = $false; Message = '' }
    $ini = $script:App.IniPath
    if (-not (Test-Path -LiteralPath $ini)) { $out.Message = Tx 'Fortnite settings file not found (launch the game once)'; return $out }
    try {
        $lines = Read-IniLines $ini
        $diff = @($Changes | Where-Object { Test-GfxChangeDiffers $lines $_ })
        if ($diff.Count -eq 0) { $out.Ok = $true; $out.Message = Tx 'Fortnite graphics already set, no restart needed'; return $out }
        $was = Test-FortniteRunning
        if ($was) {
            $yes = $false
            if ($ConfirmRestart) { $yes = [bool](& $ConfirmRestart) }
            if (-not $yes) { $out.Declined = $true; $out.Message = Tx 'graphics not applied (Fortnite left open)'; return $out }
            Stop-FortniteGame
            $lines = Read-IniLines $ini   # on relit : le jeu a reecrit le fichier en se fermant
        }
        $bak = Get-BackupFilePath $ini
        if (-not (Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $ini -Destination $bak }
        $item = Get-Item -LiteralPath $ini
        if ($item.IsReadOnly) { $item.IsReadOnly = $false }
        foreach ($c in $Changes) { Set-GfxChange $lines $c }
        Save-IniLines $ini $lines
        $out.Ok = $true; $out.Changed = $true
        if ($was) {
            if (Start-FortniteGame) { $out.Relaunched = $true; $out.Message = Tx 'graphics applied, Fortnite restarted' }
            else { $out.Message = Tx 'graphics applied (could not relaunch Fortnite: start it from Epic)' }
        } else { $out.Message = Tx 'Fortnite graphics applied' }
        Write-Log INFO "Graphics: $($diff.Count) value(s) changed, relaunch=$($out.Relaunched)"
    } catch {
        $out.Message = Tx 'Fortnite file error: {0}' $_.Exception.Message
        Write-Log ERROR $out.Message
    }
    return $out
}

# --- Secours : copie du fichier d'origine faite lors de la toute premiere modification ---
# Named <file>.fastconfig-backup; a copy made by an older version (<file>.sauvegarde) is still found and used.
function Get-BackupFilePath([string]$File) {
    $old = "$File.sauvegarde"; $new = "$File.fastconfig-backup"
    if (-not (Test-Path -LiteralPath $new) -and (Test-Path -LiteralPath $old)) { return $old }
    return $new
}
function Get-FortniteBackupPath { Get-BackupFilePath $script:App.IniPath }

function Restore-FortniteBackup([scriptblock]$ConfirmRestart = $null) {
    $out = [pscustomobject]@{ Ok = $false; Message = '' }
    $bak = Get-FortniteBackupPath
    if (-not (Test-Path -LiteralPath $bak)) { $out.Message = Tx 'no backup of the Fortnite file exists yet'; return $out }
    try {
        if (Test-FortniteRunning) {
            $yes = $false
            if ($ConfirmRestart) { $yes = [bool](& $ConfirmRestart) }
            if (-not $yes) { $out.Message = Tx 'restore cancelled (Fortnite left open)'; return $out }
            Stop-FortniteGame
        }
        $item = Get-Item -LiteralPath $script:App.IniPath -ErrorAction SilentlyContinue
        if ($item -and $item.IsReadOnly) { $item.IsReadOnly = $false }
        Copy-Item -LiteralPath $bak -Destination $script:App.IniPath -Force
        $out.Ok = $true; $out.Message = Tx 'original Fortnite file restored' -C step
        # asked for the original file: the rendering mode is not written over it again
        if (Get-Command Clear-RendererChoice -ErrorAction SilentlyContinue) { Clear-RendererChoice }
        Write-Log INFO 'Fortnite file restored from backup'
    } catch { $out.Message = Tx 'restore failed: {0}' $_.Exception.Message; Write-Log ERROR $out.Message }
    return $out
}

# ---------- Force motion blur off (Engine.ini, user's click only) ----------
# The in-game switch (bMotionBlur) is not always honoured: some players still see blur in the lobby and on creative islands.
# Community fix: Unreal console variables in Engine.ini under [SystemSettings]. Kept to three, all standard Unreal cvars:
#   r.MotionBlurQuality=0        motion blur quality 0 = post-process motion blur off
#   r.MotionBlur.Max=0           maximum blur length (percent of screen width) 0 = no streak left
#   r.DefaultFeature.MotionBlur=0  project default of the motion blur post-process feature = off
# UNVERIFIED for Fortnite: the web research found these lines documented for other Unreal games only, none confirming that
# Fortnite's lobby reads them. Epic does not support Engine.ini edits: Fortnite may ignore or rewrite the file and the
# anti-cheat risk cannot be ruled out. Only our own lines (between the two marker comments) are ever added or removed.
$script:EngMbLines = @('r.MotionBlurQuality=0', 'r.MotionBlur.Max=0', 'r.DefaultFeature.MotionBlur=0')
$script:EngMbBegin = '; FastConfig begin: force motion blur off'   # i18n-ok
$script:EngMbEnd = '; FastConfig end'   # i18n-ok
function Get-EngineIniPath { Join-Path (Split-Path -Parent ([string]$script:App.IniPath)) 'Engine.ini' }

# Current state: On (our block is there) | Off | Other (the player's own file already sets one of these cvars) | Unknown (cannot read).
function Get-EngineMotionBlurState {
    $p = Get-EngineIniPath
    if (-not (Test-Path -LiteralPath $p)) { return [pscustomobject]@{ State = 'Off'; Path = $p; Exists = $false } }   # i18n-ok
    try { $lines = Read-IniLines $p } catch { return [pscustomobject]@{ State = 'Unknown'; Path = $p; Exists = $true } }   # i18n-ok
    $b = $lines.IndexOf($script:EngMbBegin)
    if ($b -ge 0 -and $lines.IndexOf($script:EngMbEnd) -gt $b) { return [pscustomobject]@{ State = 'On'; Path = $p; Exists = $true } }   # i18n-ok
    $keys = @($script:EngMbLines | ForEach-Object { $_.Split('=')[0] })
    $mine = @($lines | Where-Object { $l = $_.Trim(); @($keys | Where-Object { $l -like "$_=*" }).Count })
    [pscustomobject]@{ State = $(if ($mine.Count) { 'Other' } else { 'Off' }); Path = $p; Exists = $true }   # i18n-ok
}

# $On = $true writes the block (timestamped backup of the original first), $false removes exactly that block.
function Set-EngineMotionBlurOff([bool]$On) {
    $out = [pscustomobject]@{ Ok = $false; Message = ''; Backup = '' }
    $p = Get-EngineIniPath
    try {
        if (Test-FortniteRunning) { $out.Message = Tx 'Close Fortnite first: it may rewrite the file. Try again, the change applies on the next launch.'; return $out }
        $st = Get-EngineMotionBlurState
        if ($st.State -eq 'Unknown') { $out.Message = Tx 'Engine.ini could not be read.'; return $out }
        $dir = Split-Path -Parent $p
        if ($On) {
            if ($st.State -eq 'On') { $out.Ok = $true; $out.Message = Tx 'Already on.'; return $out }
            if ($st.State -eq 'Other') { $out.Message = Tx 'Your Engine.ini already sets motion blur lines of its own. FastConfig leaves them alone.'; return $out }
            if (-not (Test-Path -LiteralPath $dir)) { $out.Message = Tx 'Fortnite config folder not found. Start Fortnite once first.'; return $out }
            $lines = New-Object 'Collections.Generic.List[string]'
            if ($st.Exists) {
                $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
                $bak = Join-Path $dir "Engine.ini.fastconfig-$stamp.bak"
                Copy-Item -LiteralPath $p -Destination $bak -ErrorAction Stop
                $out.Backup = $bak
                $cur = Read-IniLines $p; foreach ($x in $cur) { $lines.Add([string]$x) }
            }
            $r = Get-IniRange $lines 'SystemSettings'
            if ($r) {
                $at = $r[0] + 1
                $lines.Insert($at, $script:EngMbEnd)
                for ($i = $script:EngMbLines.Count - 1; $i -ge 0; $i--) { $lines.Insert($at, $script:EngMbLines[$i]) }
                $lines.Insert($at, $script:EngMbBegin)
            } else {
                $lines.Add($script:EngMbBegin); $lines.Add('[SystemSettings]'); foreach ($x in $script:EngMbLines) { $lines.Add($x) }; $lines.Add($script:EngMbEnd)
            }
            Save-IniLines $p $lines
            $out.Ok = $true; $out.Message = Tx 'Motion blur forced off. Takes effect the next time Fortnite starts.'
        } else {
            if ($st.State -ne 'On') { $out.Ok = $true; $out.Message = Tx 'Nothing of ours in Engine.ini.'; return $out }
            $lines = New-Object 'Collections.Generic.List[string]'
            $cur = Read-IniLines $p; foreach ($x in $cur) { $lines.Add([string]$x) }
            $b = $lines.IndexOf($script:EngMbBegin); $e = $lines.IndexOf($script:EngMbEnd)
            $lines.RemoveRange($b, $e - $b + 1)
            if (@($lines | Where-Object { $_.Trim() }).Count -eq 0) { Remove-Item -LiteralPath $p -Force -ErrorAction Stop }   # we created the file: gone again
            else { Save-IniLines $p $lines }
            $out.Ok = $true; $out.Message = Tx 'Removed. Engine.ini is as it was.'
        }
    } catch { $out.Message = Tx 'Engine.ini: {0}' $_.Exception.Message; Write-Log ERROR $out.Message }
    return $out
}
