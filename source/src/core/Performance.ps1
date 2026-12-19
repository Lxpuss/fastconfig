# Optimiseur de session (onglet Performance) : TOUT est reversible.
#
# Principe : avant de changer quoi que ce soit, on memorise la valeur d'origine dans
# $script:Store.perfSnapshot (ecrit sur le disque tout de suite) ; on restaure ensuite
# depuis ce snapshot, meme apres un plantage ou un redemarrage de l'appli.
#   dnd   : { existed, value }  valeur d'origine de ToastEnabled (existed = $false -> on supprime la valeur)
#   power : { guid }            plan d'alimentation actif avant la session
#
# Les acces au registre et a powercfg passent par $script:PerfIO (scriptblocks) : les tests les remplacent.

$script:PerfToastKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications'
$script:HighPerfGuid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$script:GuidPattern = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
$script:PerfOkPlanName = '(?i)haute perf|performances? (élevées?|optimales?|maximales?)|high perf|ultimate|best perf'
$script:PerfSessionOn = $false
$script:PerfRaised = @{}

$script:PerfIO = @{
    RegRead     = { param($Key, $Name) try { (Get-ItemProperty -LiteralPath $Key -Name $Name -ErrorAction Stop).$Name } catch { $null } }
    RegWrite    = { param($Key, $Name, $Value) if (-not (Test-Path -LiteralPath $Key)) { [void](New-Item -Path $Key -Force) }; [void](New-ItemProperty -LiteralPath $Key -Name $Name -Value ([int]$Value) -PropertyType DWord -Force) }
    RegDelete   = { param($Key, $Name) Remove-ItemProperty -LiteralPath $Key -Name $Name -ErrorAction SilentlyContinue }
    PowerActive = { (powercfg /getactivescheme) -join "`n" }
    PowerList   = { (powercfg /list) -join "`n" }
    PowerSet    = { param($Guid) $null = powercfg /setactive $Guid; ($LASTEXITCODE -eq 0) }
}

function New-PerfResult { [pscustomobject]@{ Ok = $true; Changed = $false; Messages = (New-Object Collections.Generic.List[string]) } }

# ---------- Reglages (valeurs strictes : un fichier trafique ne peut rien activer par accident) ----------
function ConvertTo-StrictBool($Value) {
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double]) { return ($Value -eq 1) }
    if ($Value -is [string]) { return ($Value.Trim() -in @('true', '1')) }
    return $false
}

function Get-PerfOptions($Settings = $null) {
    if ($null -eq $Settings) { $Settings = $script:Store.settings }
    $get = { param($n) $p = if ($Settings) { $Settings.PSObject.Properties[$n] } else { $null }; if ($p) { ConvertTo-StrictBool $p.Value } else { $false } }
    $statsHidden = (Test-Path Function:\Test-V2Hidden) -and (Test-V2Hidden 'stats')   # V1: a saved stats overlay never shows (src\core\Paths.ps1)
    [pscustomobject]@{
        Dnd      = (& $get 'perfDnd')
        Power    = (& $get 'perfPower')
        Priority = (& $get 'perfPriority')
        Monitor  = (& $get 'perfMonitor') -and -not $statsHidden
        ShowFps  = (& $get 'perfShowFps') -and -not $statsHidden
    }
}

# ---------- Snapshot ----------
function Get-PerfSnapObject {
    if ($null -eq $script:Store.perfSnapshot) { $script:Store.perfSnapshot = [pscustomobject]@{ dnd = $null; power = $null } }
    $s = $script:Store.perfSnapshot
    foreach ($n in 'dnd', 'power') { if (-not $s.PSObject.Properties[$n]) { Add-Member -InputObject $s -NotePropertyName $n -NotePropertyValue $null } }
    return $s
}
function Get-SnapPart($Name) { $s = $script:Store.perfSnapshot; if ($null -eq $s) { return $null }; $p = $s.PSObject.Properties[$Name]; if ($p) { return $p.Value } else { return $null } }
function Set-SnapPart($Name, $Value) { $s = Get-PerfSnapObject; $s.$Name = $Value; Save-Store }
# Le snapshot disparait quand il ne reste plus rien a restaurer.
function Clear-SnapPart($Name) {
    $s = Get-PerfSnapObject; $s.$Name = $null
    if ($null -eq $s.dnd -and $null -eq $s.power) { $script:Store.perfSnapshot = $null }
    Save-Store
}
function Test-PerfSnapshot { [bool](($null -ne $script:Store.perfSnapshot -and ((Get-SnapPart 'dnd') -or (Get-SnapPart 'power'))) -or ((Get-Command Test-OptDnsSnapshot -ErrorAction SilentlyContinue) -and (Test-OptDnsSnapshot)) -or ((Get-Command Test-BoostSnapshot -ErrorAction SilentlyContinue) -and (Test-BoostSnapshot))) }   # + DNS (Optimize.ps1) + Boost (Boost.ps1)

# ---------- a) Ne pas deranger ----------
# Coupe les bannieres de notification Windows (ToastEnabled=0). L'assistant de concentration (Focus Assist)
# n'a pas d'interface officielle stable : on n'y touche PAS, et on ne pretend pas le contraire.
function Enable-PerfDnd {
    $r = New-PerfResult
    if (Get-SnapPart 'dnd') { $r.Messages.Add((Tx 'notifications already muted by the session')); return $r }
    $orig = & $script:PerfIO.RegRead $script:PerfToastKey 'ToastEnabled'
    $part = [pscustomobject]@{ existed = ($null -ne $orig); value = $(if ($null -ne $orig) { [int]$orig } else { 1 }) }
    Set-SnapPart 'dnd' $part                      # d'abord memoriser, ensuite modifier
    try {
        & $script:PerfIO.RegWrite $script:PerfToastKey 'ToastEnabled' 0
        $r.Changed = $true
        $r.Messages.Add((Tx 'notification banners muted (Focus Assist is not changed)'))
    } catch {
        Clear-SnapPart 'dnd'; $r.Ok = $false
        $r.Messages.Add((Tx 'notifications not muted: {0}' $_.Exception.Message))
        Write-Log ERROR "Do not disturb: $($_.Exception.Message)"
    }
    return $r
}

function Restore-PerfDnd {
    $r = New-PerfResult
    $part = Get-SnapPart 'dnd'
    if (-not $part) { return $r }
    try {
        if ($part.existed) {
            $v = 1; try { $v = [int]$part.value } catch { }
            if ($v -ne 0 -and $v -ne 1) { $v = 1 }
            & $script:PerfIO.RegWrite $script:PerfToastKey 'ToastEnabled' $v
        } else { & $script:PerfIO.RegDelete $script:PerfToastKey 'ToastEnabled' }
        Clear-SnapPart 'dnd'; $r.Changed = $true
        $r.Messages.Add((Tx 'notifications restored'))
    } catch {
        $r.Ok = $false; $r.Messages.Add((Tx 'notifications not restored: {0}' $_.Exception.Message))
        Write-Log ERROR "Notifications restore: $($_.Exception.Message)"
    }
    return $r
}

# ---------- b) Plan d'alimentation ----------
function Get-PerfActivePlan {
    try {
        $t = [string](& $script:PerfIO.PowerActive)
        $m = [regex]::Match($t, $script:GuidPattern)
        if (-not $m.Success) { return $null }
        $n = [regex]::Match($t, '\((.+)\)')
        [pscustomobject]@{ Guid = $m.Value.ToLowerInvariant(); Name = $(if ($n.Success) { $n.Groups[1].Value.Trim() } else { '' }) }
    } catch { return $null }
}

function Test-PerfPlanExists([string]$Guid) {
    try { return ([string](& $script:PerfIO.PowerList)).ToLowerInvariant().Contains($Guid.ToLowerInvariant()) } catch { return $false }
}

function Enable-PerfPower {
    $r = New-PerfResult
    if (Get-SnapPart 'power') { $r.Messages.Add((Tx 'power plan already managed by the session')); return $r }
    $act = Get-PerfActivePlan
    if (-not $act) { $r.Ok = $false; $r.Messages.Add((Tx 'current power plan unreadable, nothing changed')); return $r }
    if ($act.Guid -eq $script:HighPerfGuid -or $act.Name -match $script:PerfOkPlanName) {
        $r.Messages.Add((Tx 'power plan already high-performance ({0}), nothing to change' $act.Name)); return $r
    }
    if (-not (Test-PerfPlanExists $script:HighPerfGuid)) {
        $r.Messages.Add((Tx 'High performance plan not found on this PC: power plan left as is')); return $r
    }
    Set-SnapPart 'power' ([pscustomobject]@{ guid = $act.Guid })   # d'abord memoriser
    $ok = $false; try { $ok = [bool](& $script:PerfIO.PowerSet $script:HighPerfGuid) } catch { }
    if ($ok) { $r.Changed = $true; $r.Messages.Add((Tx 'High performance power plan enabled')) }
    else { Clear-SnapPart 'power'; $r.Ok = $false; $r.Messages.Add((Tx 'could not enable the High performance power plan')) }
    return $r
}

function Restore-PerfPower {
    $r = New-PerfResult
    $part = Get-SnapPart 'power'
    if (-not $part) { return $r }
    $guid = [string]$part.guid
    if ($guid -notmatch "^$($script:GuidPattern)$") {      # on ne passe JAMAIS autre chose qu'un GUID a powercfg
        Clear-SnapPart 'power'; $r.Messages.Add((Tx 'invalid original plan in the backup, ignored')); return $r
    }
    $act = Get-PerfActivePlan
    if ($act -and $act.Guid -ne $script:HighPerfGuid) {
        Clear-SnapPart 'power'; $r.Messages.Add((Tx 'power plan changed meanwhile, left as is')); return $r
    }
    if (-not (Test-PerfPlanExists $guid)) { Clear-SnapPart 'power'; $r.Messages.Add((Tx 'previous power plan not found, left as is')); return $r }
    $ok = $false; try { $ok = [bool](& $script:PerfIO.PowerSet $guid) } catch { }
    if ($ok) { Clear-SnapPart 'power'; $r.Changed = $true; $r.Messages.Add((Tx 'original power plan restored')) }
    else { $r.Ok = $false; $r.Messages.Add((Tx 'power plan not restored (will retry at next start)')) }
    return $r
}

# ---------- c) Priorite du processus suivi (Fortnite ou l'appli choisie) ----------
# "High" au maximum, jamais "RealTime". Idempotent : ne touche que les processus qui ne sont pas deja a High.
# (Noms historiques gardes : Set-FortnitePriority / Restore-FortnitePriority agissent sur l'appli suivie.)
function Set-FortnitePriority {
    $n = 0
    $name = Get-PerfTargetProc
    foreach ($p in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
        try {
            $cur = [string]$p.PriorityClass
            if ($cur -eq 'RealTime' -or $cur -eq 'High') { continue }
            if (-not $script:PerfRaised.ContainsKey($p.Id)) { $script:PerfRaised[$p.Id] = [pscustomobject]@{ Prio = $cur; Name = $p.ProcessName } }
            $p.PriorityClass = [Diagnostics.ProcessPriorityClass]::High
            $n++
        } catch { }
    }
    return $n
}

function Restore-FortnitePriority {
    foreach ($id in @($script:PerfRaised.Keys)) {
        try {
            $e = $script:PerfRaised[$id]
            $p = Get-Process -Id $id -ErrorAction Stop
            if ($p.ProcessName -eq $e.Name -and [string]$p.PriorityClass -eq 'High') {
                $p.PriorityClass = [Diagnostics.ProcessPriorityClass]$e.Prio
            }
        } catch { }
    }
    $script:PerfRaised = @{}
}

# ---------- d) Cache de shaders ----------
function Get-FortniteSavedRoot { Join-Path $env:LOCALAPPDATA 'FortniteGame\Saved' }

# Shown sizes only: same English as before, translated units and decimal comma in French.
function Format-Bytes([long]$Bytes) { Format-UiBytes $Bytes }

function Get-DirBytes([string]$Path) {
    $sum = [long]0
    foreach ($f in @(Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue)) { $sum += $f.Length }
    return $sum
}

# LECTURE SEULE : liste les dossiers de cache de shaders reconnus sous <Saved>.
# Un dossier n'est retenu que si son nom contient PipelineCache / ShaderCache / D3DDriverByteCodeBlob ;
# Config, Logs, SaveGames, Crashes et les caches web ne sont jamais parcourus.
function Get-ShaderCacheDirs([string]$Root = '') {
    if (-not $Root) { $Root = Get-FortniteSavedRoot }
    $found = New-Object Collections.Generic.List[object]
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) { return @() }
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    $skip = '^(Config|Logs|SaveGames|Crashes|Cloud|Demos|webcache.*|PersistentDownloadDir)$'
    $match = '(?i)PipelineCache|ShaderCache|D3DDriverByteCodeBlob'
    $walk = {
        param($dir, $depth)
        foreach ($d in @(Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)) {
            if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($d.Name -match $skip) { continue }
            if ($d.Name -match $match) { $found.Add([pscustomobject]@{ Path = $d.FullName; Bytes = (Get-DirBytes $d.FullName) }); continue }
            if ($depth -lt 3) { & $walk $d.FullName ($depth + 1) }
        }
    }
    & $walk $rootFull 0
    return $found.ToArray()
}

# Supprime UNIQUEMENT les dossiers listes par Get-ShaderCacheDirs. Refuse si Fortnite est ouvert.
function Clear-ShaderCache([string]$Root = '') {
    $out = [pscustomobject]@{ Ok = $false; Freed = [long]0; Count = 0; Message = '' }
    if (-not $Root) { $Root = Get-FortniteSavedRoot }
    if (Test-FortniteRunning) { $out.Message = (Tx 'Fortnite is running: close it before clearing the cache'); return $out }
    $dirs = @(Get-ShaderCacheDirs $Root)
    if ($dirs.Count -eq 0) { $out.Ok = $true; $out.Message = (Tx 'no shader cache found: nothing to delete'); return $out }
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $errors = 0
    foreach ($d in $dirs) {
        $full = [IO.Path]::GetFullPath($d.Path)
        $name = Split-Path $full -Leaf
        # garde-fous : dans le dossier Saved, nom de cache reconnu, jamais un dossier protege
        if (-not $full.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) { continue }
        if ($name -notmatch '(?i)PipelineCache|ShaderCache|D3DDriverByteCodeBlob') { continue }
        if (($full.Substring($rootFull.Length) -split '\\') -match '^(Config|Logs|SaveGames)$') { continue }
        try {
            Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction Stop
            $out.Freed += $d.Bytes; $out.Count++
        } catch { $errors++; Write-Log WARN "Cache not deleted ($full): $($_.Exception.Message)" }
    }
    $out.Ok = ($errors -eq 0)
    $out.Message = if ($errors) { Txn $errors '{1} freed ({2} folder(s)); {0} folder(s) could not be deleted' '{1} freed ({2} folder(s)); {0} folder(s) could not be deleted' (Format-Bytes $out.Freed) $out.Count } else { Txn $out.Count '{1} freed ({0} folder(s))' '{1} freed ({0} folder(s))' (Format-Bytes $out.Freed) }
    Write-Log INFO "Shader cache: $($out.Message)"
    return $out
}

# ---------- e) Moniteur ----------
# Retourne Cpu / Ram / Gpu en % (Gpu = $null si indisponible, Cpu/Gpu = $null juste apres le demarrage).
# Ne bloque jamais : la mesure se fait dans un thread de fond (voir src\native\PerfSampler.cs).
function Get-PerfSample {
    $o = [pscustomobject]@{ Cpu = $null; Ram = $null; Gpu = $null; RamGb = $null }
    try {
        if (-not ('PerfSampler' -as [type])) { return $o }
        $v = [PerfSampler]::Sample()
        $gb = [PerfSampler]::RamUsedGb(); if ($gb -ge 0) { $o.RamGb = [double]$gb }
        if ($v[0] -ge 0) { $o.Cpu = [int][Math]::Round($v[0]) }
        if ($v[1] -ge 0) { $o.Ram = [int][Math]::Round($v[1]) }
        if ($v[2] -ge 0) { $o.Gpu = [int][Math]::Round($v[2]) }
    } catch { }
    return $o
}

# ---------- f) Vrais FPS ----------
# Un petit assistant (src\app\FpsHelper.ps1) tourne avec les droits administrateur, lance UNIQUEMENT quand
# l'utilisateur active "Show FPS" (une demande UAC). Il lit les evenements ETW "Present" de DXGI (lecture passive,
# aucune injection : compatible anti-triche) et ecrit les FPS de chaque processus dans un petit fichier texte.
# Il s'arrete tout seul quand l'appli se ferme (processus parent disparu) ou quand le fichier .stop apparait.
$script:FpsHelperOn = $false
$script:FpsHelperStarted = [datetime]::MinValue
$script:FpsHelperStartedFt = [long]0

$script:FpsIO = @{
    # Leve une Win32Exception (code 1223) si l'utilisateur refuse la demande UAC.
    Launch  = { param([string]$Exe, [string]$ArgLine, [bool]$Elevate)
        $si = New-Object Diagnostics.ProcessStartInfo $Exe, $ArgLine
        $si.UseShellExecute = $true; $si.WindowStyle = 'Hidden'
        if ($Elevate) { $si.Verb = 'runas' }
        [void][Diagnostics.Process]::Start($si) }
    IsAdmin = { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
}

function Get-FpsFile { Join-Path $script:App.DataDir 'fps.txt' }
function Test-IsAdmin { try { return [bool](& $script:FpsIO.IsAdmin) } catch { return $false } }
function Test-FpsHelperOn { [bool]$script:FpsHelperOn }

# Lit le fichier ecrit par l'assistant. Alive = ecrit il y a moins de 3 s.
function Read-FpsHelperFile([string]$Path = '', [long]$Now = 0) {
    if (-not $Path) { $Path = Get-FpsFile }
    if ($Now -le 0) { $Now = [DateTime]::UtcNow.ToFileTimeUtc() }
    $o = [pscustomobject]@{ Alive = $false; Ok = $false; Status = 'none'; Error = ''; Time = [long]0; Procs = @{} }
    $text = $null
    try { if (Test-Path -LiteralPath $Path) { $text = [IO.File]::ReadAllText($Path) } } catch { return $o }
    if (-not $text) { return $o }
    $lines = @($text -split "`n")
    if ($lines[0].Trim() -ne 'FPSHELPER 1') { $o.Status = 'invalid'; return $o }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    foreach ($raw in $lines) {
        $l = $raw.Trim()
        try {
            if ($l -match '^time (\d{1,19})$') { $o.Time = [long]$Matches[1]; $o.Alive = ([Math]::Abs($Now - $o.Time) -le 30000000) }
            elseif ($l -eq 'status ok') { $o.Ok = $true; $o.Status = 'ok' }
            elseif ($l -match '^status error ?(.{0,300})') { $o.Ok = $false; $o.Error = $Matches[1].Trim(); $o.Status = $(if ($o.Error -eq 'stopped') { 'stopped' } else { 'error' }) }
            elseif ($l -match '^p (\d{1,9}) (\d{1,6}(?:\.\d+)?) (\d{1,7}(?:\.\d+)?) (-?\d{1,6}(?:\.\d+)?)$') {
                $id = [int]$Matches[1]
                $o.Procs[$id] = [pscustomobject]@{ Pid = $id; Fps = [double]::Parse($Matches[2], $inv); FrameMs = [double]::Parse($Matches[3], $inv); Low1 = [double]::Parse($Matches[4], $inv) }
            }
        } catch { }
    }
    return $o
}

# Choisit le processus a afficher : le jeu suivi (le plus rapide s'il y en a plusieurs), sinon l'appli au premier plan.
function Select-FpsTarget($Data, $Pids, [int]$Foreground = 0) {
    $best = $null
    foreach ($id in @($Pids)) {
        if ($null -eq $id) { continue }
        $p = $Data.Procs[[int]$id]
        if ($p -and (-not $best -or $p.Fps -gt $best.Fps)) { $best = $p }
    }
    if (-not $best -and $Foreground -gt 0 -and $Foreground -ne $PID) { $best = $Data.Procs[[int]$Foreground] }
    return $best
}

function Get-FpsTargetPids { if ('ProcCache' -as [type]) { return @([ProcCache]::Pids([string](Get-PerfTargetProc))) }; @(Get-Process -Name (Get-PerfTargetProc) -ErrorAction SilentlyContinue | ForEach-Object { $_.Id }) }

# Etat pour l'interface : off / starting / waiting / ok / error (+ Fps, Low1, nom du processus).
function Get-FpsReading {
    $r = [pscustomobject]@{ State = 'off'; Fps = -1.0; Low1 = -1.0; FrameMs = -1.0; Pid = 0; Name = ''; Message = '' }
    if (-not $script:FpsHelperOn) { return $r }
    $d = Read-FpsHelperFile
    $fresh = $d.Time -ge $script:FpsHelperStartedFt
    if ($fresh -and ($d.Status -eq 'error' -or $d.Status -eq 'stopped')) {
        $r.State = 'error'; $r.Message = $(if ($d.Status -eq 'stopped') { 'FPS helper stopped' } else { $d.Error }); return $r   # i18n-ok
    }
    if (-not $fresh -or -not $d.Alive -or -not $d.Ok) {
        if (((Get-Date) - $script:FpsHelperStarted).TotalSeconds -lt 20) { $r.State = 'starting'; $r.Message = 'starting the FPS counter...' }   # i18n-ok
        else { $r.State = 'error'; $r.Message = 'FPS helper not responding' }   # i18n-ok
        return $r
    }
    $fg = 0
    try { if ('FpsEtw' -as [type]) { $fg = [FpsEtw]::ForegroundPid() } } catch { }
    $t = Select-FpsTarget $d @(Get-FpsTargetPids) $fg
    if (-not $t) { $r.State = 'waiting'; $r.Message = 'waiting for a game to draw frames (DirectX)'; return $r }   # i18n-ok
    $r.State = 'ok'; $r.Fps = $t.Fps; $r.Low1 = $t.Low1; $r.FrameMs = $t.FrameMs; $r.Pid = $t.Pid
    try { $r.Name = (Get-Process -Id $t.Pid -ErrorAction Stop).ProcessName } catch { }
    return $r
}

# Short word for the stats overlay when there is no FPS number: why. '' when there is a real value.
# Reading messages and overlay hints stay English (compared / tested); translated where shown (Format-FpsStatus, Monitor.cs).
$script:FpsMessageWords = @('FPS helper stopped', 'FPS helper not responding', 'needs admin (Windows refused the ETW session)')   # i18n: keys
$script:FpsHintWords = @('starting', 'no game', 'needs admin', 'error', 'off')   # i18n: keys#fps
function Get-FpsHint($Reading, [bool]$Admin) {
    switch ([string]$Reading.State) {
        'ok' { return '' }
        'starting' { return 'starting' }
        'waiting' { return 'no game' }   # i18n-ok
        'error' { return $(if ([string]$Reading.Message -match 'denied|admin|elevat|privilege') { 'needs admin' } else { 'error' }) }   # i18n-ok
        default { return $(if ($Admin) { 'off' } else { 'needs admin' }) }   # i18n-ok
    }
}

# Lance l'assistant. Sans droits admin, Windows affiche UNE demande UAC (refus = Cancelled, rien d'autre ne change).
# -Synthetic (tests) : faux evenements, jamais d'elevation.
function Start-FpsHelper([switch]$Synthetic) {
    $r = [pscustomobject]@{ Ok = $false; Cancelled = $false; Elevated = $false; Message = '' }
    $helper = Join-Path $script:App.Root 'src\app\FpsHelper.ps1'
    if (-not (Test-Path -LiteralPath $helper)) { $r.Message = (Tx 'FPS helper missing'); return $r }
    $out = Get-FpsFile
    $stop = "$out.stop"
    # un ancien assistant est peut-etre encore en train de s'arreter : on lui laisse le temps de lire le .stop
    for ($i = 0; $i -lt 15 -and (Test-Path -LiteralPath $stop); $i++) { Start-Sleep -Milliseconds 100 }
    Remove-Item -LiteralPath $stop -Force -ErrorAction SilentlyContinue
    $argLine = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$helper`" -ParentPid $PID -OutFile `"$out`""
    if ($Synthetic) { $argLine += ' -Synthetic' }
    $exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $elevate = (-not $Synthetic) -and -not (Test-IsAdmin)
    try {
        & $script:FpsIO.Launch $exe $argLine $elevate
        $script:FpsHelperOn = $true
        $script:FpsHelperStarted = Get-Date
        $script:FpsHelperStartedFt = [DateTime]::UtcNow.ToFileTimeUtc()
        $r.Ok = $true; $r.Elevated = $elevate; $r.Message = (Tx 'FPS counter starting')
        Write-Log INFO "FPS helper started (elevation requested: $elevate)"
    } catch {
        $e = $_.Exception
        while ($e.InnerException -and -not ($e -is [ComponentModel.Win32Exception])) { $e = $e.InnerException }
        if ($e -is [ComponentModel.Win32Exception] -and $e.NativeErrorCode -eq 1223) {
            $r.Cancelled = $true; $r.Message = (Tx 'FPS counter cancelled: admin rights were not granted')
        } else { $r.Message = (Tx 'FPS helper not started: {0}' $e.Message) }
        Write-Log WARN "FPS helper: $($r.Message)"
    }
    return $r
}

# Demande a l'assistant de s'arreter (il ne peut pas etre tue d'ici : il a plus de droits que nous).
function Stop-FpsHelper {
    if (-not $script:FpsHelperOn) { return }
    $script:FpsHelperOn = $false
    try { [IO.File]::WriteAllText("$(Get-FpsFile).stop", 'stop') } catch { }
    Write-Log INFO 'FPS helper asked to stop'
}

# ---------- Session ----------
# PC boost (do not disturb, power plan, priority, DNS, apps to close, Boost tweaks) runs only while FastConfig is Active with
# the selected preset's PC boost switch on (preset.mBoost, "Include in Activate"): that switch is the one master
# (docs\REVIEW-usability-final.md P1-2). The boost LIST itself is shared by every preset. PerfSessionOn = Start-PerfSession ran
# (Activate with boost on); the second half covers a restart while Active.
function Test-PcBoostOn { [bool]((Test-Path Function:\Test-PcBoostAny) -and (Test-PcBoostAny)) }   # 0.9.2: any PC boost module armed (src\core\BoostModules.ps1)
function Test-PcBoostSession { [bool]($script:PerfSessionOn -or ($script:Store -and $script:Store.state.active -and (Test-PcBoostOn))) }
function Test-PerfSessionActive { [bool](Test-PcBoostSession) }

# Met la session en accord avec les options cochees : applique ce qui manque, retire ce qui est decoche.
function Sync-PerfSession {
    $res = New-PerfResult
    $o = Get-PerfOptions
    $steps = @(
        @{ On = $o.Dnd;   Part = 'dnd';   Enable = { Enable-PerfDnd };   Restore = { Restore-PerfDnd } },
        @{ On = $o.Power; Part = 'power'; Enable = { Enable-PerfPower }; Restore = { Restore-PerfPower } }
    )
    foreach ($s in $steps) {
        $x = $null
        if ($s.On) { if (-not (Get-SnapPart $s.Part)) { $x = & $s.Enable } }
        elseif (Get-SnapPart $s.Part) { $x = & $s.Restore }
        if ($x) { foreach ($m in $x.Messages) { $res.Messages.Add($m) }; if (-not $x.Ok) { $res.Ok = $false }; if ($x.Changed) { $res.Changed = $true } }
    }
    if (Get-Command Sync-OptDns -ErrorAction SilentlyContinue) {   # fast DNS (src\core\Optimize.ps1)
        $x = Sync-OptDns; foreach ($m in $x.Messages) { $res.Messages.Add($m) }; if (-not $x.Ok) { $res.Ok = $false }; if ($x.Changed) { $res.Changed = $true }
    }
    if ($o.Priority) {
        if (Test-PerfTargetRunning) { $n = Set-FortnitePriority; if ($n -gt 0) { $res.Messages.Add((Tx '{0} priority raised' ((Get-PerfTarget).Name))) } }
    } else { Restore-FortnitePriority }
    return $res
}

# Appele a l'activation du mode : n'applique que les options cochees.
function Start-PerfSession {
    $script:PerfSessionOn = $true
    $res = Sync-PerfSession
    if (Get-Command Start-BoostSession -ErrorAction SilentlyContinue) {   # Boost tab (src\core\Boost.ps1)
        $x = Start-BoostSession; foreach ($m in $x.Messages) { $res.Messages.Add($m) }; if (-not $x.Ok) { $res.Ok = $false }; if ($x.Changed) { $res.Changed = $true }
    }
    if (Get-Command Invoke-OptTick -ErrorAction SilentlyContinue) { try { Invoke-OptTick } catch { Write-Log WARN "Optimize: $($_.Exception.Message)" } }   # background apps close now
    if ($res.Changed -or $res.Messages.Count) { Write-Log INFO "Perf session: $($res.Messages -join ' | ')" }
    return $res
}

# Appele au retour a la normale / a la fermeture / au demarrage apres plantage : restaure TOUT depuis le snapshot.
function Stop-PerfSession {
    $res = New-PerfResult
    $parts = @((Restore-PerfDnd), (Restore-PerfPower))
    if (Get-Command Restore-OptDns -ErrorAction SilentlyContinue) { $parts += Restore-OptDns }
    if (Get-Command Stop-BoostSession -ErrorAction SilentlyContinue) { $parts += Stop-BoostSession }   # Boost tab
    foreach ($x in $parts) {
        foreach ($m in $x.Messages) { $res.Messages.Add($m) }
        if (-not $x.Ok) { $res.Ok = $false }
        if ($x.Changed) { $res.Changed = $true }
    }
    Restore-FortnitePriority
    $script:PerfSessionOn = $false
    if ($res.Messages.Count) { Write-Log INFO "Perf session ended: $($res.Messages -join ' | ')" }
    return $res
}

# Appele toutes les 2 s par Invoke-Tick : priorite (tant que le jeu tourne) + moniteur.
# -Part 1: priority + background apps + Boost, -Part 2: the stats overlay / page numbers (the sliced tick runs them 400 ms apart); no -Part: all.
function Invoke-PerfTick([int]$Part = 0) {
    $st = Test-Path Function:\Step-Tick
    if ($Part -ne 2) {
        if ($st) { Step-Tick 'perf:priority' }
        if (Test-PerfSessionActive) {
            $o = Get-PerfOptions
            if ($o.Priority -and (Test-PerfTargetRunning)) { [void](Set-FortnitePriority) }
        }
        if ($st) { Step-Tick 'perf:opt-tick' }
        if (Test-Path Function:\Invoke-OptTick) { try { Invoke-OptTick } catch { Write-Log WARN "Optimize: $($_.Exception.Message)" } }   # apps, alerts, session history
        if ($st) { Step-Tick 'perf:boost-tick' }
        if (Test-Path Function:\Invoke-BoostTick) { try { Invoke-BoostTick } catch { Write-Log WARN "Boost: $($_.Exception.Message)" } }   # Boost tab: game started / closed
    }
    if ($Part -ne 1) {
        if ($st) { Step-Tick 'perf:update-ui' }
        if (Test-Path Function:\Update-PerfUi) { Update-PerfUi }
    }
}

# ---------- API pour le menu rapide en jeu ----------
function Get-PerfMonitorOn { [bool](Get-PerfOptions).Monitor }

# Affiche / masque le calque ET memorise le reglage (utilisable sans que la page Performance soit ouverte).
function Set-PerfMonitorOn([bool]$On) {
    $script:Store.settings.perfMonitor = $On
    Save-Store
    $script:PerfOverlayManual = $false
    if (Get-Command Update-PerfUi -ErrorAction SilentlyContinue) { Update-PerfUi -Force }
    if (Get-Command Sync-PerfMonitorSwitch -ErrorAction SilentlyContinue) { Sync-PerfMonitorSwitch }
}
# ---------- g) Appli suivie (FPS, calque de chiffres, priorite) ----------
# settings.perfTarget : 'fortnite' (defaut) | 'custom' (+ settings.perfFpsProcess = nom du processus, sans .exe).
# Ancien fichier sans perfTarget mais avec perfFpsProcess rempli : 'custom'. Nom vide ou invalide : Fortnite.
$script:PerfTargetSkip = '^(?i)(explorer|ApplicationFrameHost|TextInputHost|SystemSettings|ShellExperienceHost|StartMenuExperienceHost|SearchHost|SearchApp|LockApp|dwm|powershell|pwsh|WindowsTerminal|conhost|cmd|Taskmgr|FastConfig)$'
$script:PerfTargetIO = @{
    Windows = { @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero -and $_.Id -ne $PID } | ForEach-Object { [pscustomobject]@{ Name = $_.ProcessName; Title = [string]$_.MainWindowTitle } }) }
    Running = { param([string]$Name) if ('ProcCache' -as [type]) { return [ProcCache]::Running($Name) }; @(Get-Process -Name $Name -ErrorAction SilentlyContinue).Count -gt 0 }
}

# "C:\Games\cs2.exe" / "cs2.exe" / "cs2" -> "cs2". Anything that is not a plain process name -> ''.
function ConvertTo-PerfProcName([string]$Name) {
    $n = ([string]$Name).Trim().Trim('"')
    if ($n -match '[\\/]') { $n = Split-Path $n -Leaf }
    $n = ($n -replace '(?i)\.exe$', '').Trim()
    if ($n -notmatch '^[\w.\- ]{1,64}$') { return '' }
    return $n
}

function Get-PerfSettingValue($Settings, [string]$Name) { if ($Settings -and $Settings.PSObject.Properties[$Name]) { return $Settings.$Name }; return $null }
function Set-PerfSettingValue([string]$Name, $Value) {
    $s = $script:Store.settings
    if ($s.PSObject.Properties[$Name]) { $s.$Name = $Value } else { $s | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force }
}

# Mode = what is followed ('fortnite' | 'custom'), UiMode = what the selector shows (custom chosen, name still empty).
# The active game's app (CS2, Valorant...) when it is not Fortnite: the target follows the game picked on Home.
function Get-PerfActiveGameTarget {
    if (-not (Test-Path 'function:Get-ActiveGame')) { return $null }
    try {
        $g = Get-ActiveGame
        if (-not $g -or [string]$g.Id -eq 'fortnite') { return $null }
        $exe = ConvertTo-PerfProcName ([string]@($g.Exes)[0])
        if (-not $exe) { return $null }
        return [pscustomobject]@{ Mode = 'custom'; UiMode = 'custom'; Proc = $exe; Custom = $exe; Name = $(if ($g.Name) { [string]$g.Name } else { $exe }) }
    } catch { return $null }
}

function Get-PerfTarget($Settings = $null) {
    $own = ($null -eq $Settings)
    if ($own) { $Settings = $script:Store.settings }
    $t = [string](Get-PerfSettingValue $Settings 'perfTarget')
    $proc = ConvertTo-PerfProcName ([string](Get-PerfSettingValue $Settings 'perfFpsProcess'))
    $ui = if ($t -ieq 'custom' -or ($t -ine 'fortnite' -and $proc)) { 'custom' } else { 'fortnite' }
    $custom = ($ui -eq 'custom' -and $proc)
    if ($own -and -not $custom) { $ag = Get-PerfActiveGameTarget; if ($ag) { return $ag } }   # no app picked by hand: follow the active game
    $name = 'Fortnite'
    if ($custom) {
        $name = $proc
        if (Get-Command Get-GameDisplayName -ErrorAction SilentlyContinue) { try { $name = [string](Get-GameDisplayName $proc) } catch { } }
    }
    [pscustomobject]@{ Mode = $(if ($custom) { 'custom' } else { 'fortnite' }); UiMode = $ui; Proc = $(if ($custom) { $proc } else { [string]$script:App.FortniteProc }); Custom = $proc; Name = $name }
}
function Get-PerfTargetProc { (Get-PerfTarget).Proc }
function Test-PerfTargetRunning { try { return [bool](& $script:PerfTargetIO.Running (Get-PerfTargetProc)) } catch { return $false } }

# Changes the followed app. $Proc '' keeps the current custom name. Returns $false for an invalid name.
function Set-PerfTarget([string]$Mode, [string]$Proc = '') {
    $before = Get-PerfTargetProc
    if ($Mode -ieq 'custom') {
        if ($Proc) { $n = ConvertTo-PerfProcName $Proc; if (-not $n) { return $false }; Set-PerfSettingValue 'perfFpsProcess' $n }
        Set-PerfSettingValue 'perfTarget' 'custom'
    } else { Set-PerfSettingValue 'perfTarget' 'fortnite' }
    Save-Store
    if ((Get-PerfTargetProc) -ne $before) { Restore-FortnitePriority }    # priority only ever on the followed app
    if (Get-Command Update-PerfTargetUi -ErrorAction SilentlyContinue) { Update-PerfTargetUi }
    return $true
}

# Running apps with a window, one row per process name (known games first). Rows: Exe, Name, Known.
function Get-PerfTargetCandidates {
    $rows = @{}
    $src = if ($script:GameIO -and $script:GameIO.Windows) { $script:GameIO.Windows } else { $script:PerfTargetIO.Windows }
    $skip = if ($script:GamePickSkip) { $script:GamePickSkip } else { $script:PerfTargetSkip }
    foreach ($w in @(try { & $src } catch { @() })) {
        $n = ConvertTo-PerfProcName $w.Name
        if (-not $n -or $n -match $skip -or $n -match $script:PerfTargetSkip -or $rows.ContainsKey($n.ToLower())) { continue }
        $known = $false
        if ($script:KnownGames) { foreach ($k in $script:KnownGames.Keys) { if ($k -ieq $n) { $known = $true } } }
        $title = ([string]$w.Title).Trim()
        $nm = if ($known) { Get-GameDisplayName $n } elseif ($title) { $title } else { $n }
        $rows[$n.ToLower()] = [pscustomobject]@{ Exe = $n; Name = $nm; Known = $known }
    }
    @($rows.Values | Sort-Object @{ e = { -not $_.Known } }, @{ e = { $_.Name } })
}

# ---------- h) Calque de chiffres (stats overlay) : reglages ----------
# settings.statsOverlay : onlyRunning, layout 'vertical'|'horizontal', shadow (1 px text shadow, default off), style (cohesive | mono | gradient | accent), x / y (0..1000 per mille, derniere position),
#   pos { 'WxH': { x, y } } (position par resolution d'ecran, 8 au plus), host (serveur de ping), metrics { nom: bool }.
# Couleur / taille / opacite : settings.perfColor / perfScale / perfAlpha (Get-PerfLook). Affiche : settings.perfMonitor.
# Every metric, in its default order, with its default on / off (Monitor.cs PerfRenderer.MetricIds). gputemp = NVIDIA only
# (nvml, no admin); no CPU temperature: Windows gives it only to admin / kernel drivers.
$script:StatsMetrics = [ordered]@{ fps = $true; low = $false; frametime = $false; cpu = $true; gpu = $true; ram = $true; vram = $false; gputemp = $false; ping = $false; jitter = $false; loss = $false; down = $false; up = $false; clock = $false; session = $false }
$script:StatsMetricWords = @('1% low', 'Frame time', 'GPU temp', 'Ping', 'Jitter', 'Packet loss', 'Download', 'Upload', 'Clock', 'Session')   # i18n: keys
$script:StatsMetricNames = [ordered]@{ fps = 'FPS'; low = '1% low'; frametime = 'Frame time'; cpu = 'CPU'; gpu = 'GPU'; ram = 'RAM'; vram = 'VRAM'; gputemp = 'GPU temp'; ping = 'Ping'; jitter = 'Jitter'; loss = 'Packet loss'; down = 'Download'; up = 'Upload'; clock = 'Clock'; session = 'Session' }   # i18n-ok
# Choices (first = default). anchor 'free' = the dragged per-mille spot (pos / x / y); a corner = OffX / OffY px from it.
$script:StatsChoices = [ordered]@{
    layout = @('vertical', 'horizontal', 'compact', 'grid'); labels = @('full', 'short', 'icon', 'none'); font = @('Inter', 'Bahnschrift', 'Segoe UI', 'Consolas')
    weight = @('semibold', 'medium', 'bold'); align = @('auto', 'left', 'center', 'right'); sep = @('none', 'dot', 'line'); units = @('normal', 'inline', 'none')
    anchor = @('free', 'tl', 'tr', 'bl', 'br')
}
$script:StatsRanges = [ordered]@{ track = @(-1, 4, 0); decimals = @(0, 2, 0); offX = @(0, 2000, 16); offY = @(0, 2000, 16); bgRadius = @(0, 20, 8); bgAlpha = @(10, 100, 60); bgPad = @(2, 24, 8) }
$script:StatsRefresh = @(1000, 250, 500, 2000)     # ms, first = default
# Metrics with colour thresholds (warn = amber from, bad = red from; FPS / 1% low: below). ram = %, vram = GB, frame time = ms.
$script:StatsThresholdIds = @('fps', 'low', 'frametime', 'cpu', 'gpu', 'ram', 'vram', 'gputemp', 'ping', 'jitter', 'loss')
$script:StatsProfileMax = 12
$script:StatsHosts = [ordered]@{ '1.1.1.1' = 'Cloudflare'; '8.8.8.8' = 'Google'; '9.9.9.9' = 'Quad9' }   # i18n-ok
$script:StatsPresets = [ordered]@{ 'Top left' = @(0, 0); 'Top right' = @(1000, 0); 'Bottom left' = @(0, 1000); 'Bottom right' = @(1000, 1000) }
$script:StatsPosMax = 8
# Colour styles of the numbers: cohesive (default), mono (white), gradient (soft aurora), accent (perfColor).
$script:StatsStyles = @('cohesive', 'mono', 'gradient', 'accent', 'custom')
$script:StatsStyleNames = [ordered]@{ cohesive = 'Cohesive'; mono = 'Mono'; gradient = 'Gradient'; accent = 'Accent'; custom = 'Custom' }   # i18n: keys
$script:StatsAccentDefault = '#7CC8FF'
$script:StatsEdit = $false
$script:StatsChecked = $false

function Get-StatsProp($O, [string]$Name) {
    if ($null -eq $O -or $O -is [string] -or $O -is [ValueType] -or $O -is [array]) { return $null }
    if ($O -is [Collections.IDictionary]) { if ($O.Contains($Name)) { return $O[$Name] }; return $null }
    $p = $O.PSObject.Properties[$Name]; if ($p) { return $p.Value }; return $null
}
function Get-StatsBool($Value, [bool]$Default) {
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [int] -or $Value -is [long]) { if ($Value -eq 1) { return $true }; if ($Value -eq 0) { return $false } }
    if ($Value -is [string]) { if ($Value -ieq 'true') { return $true }; if ($Value -ieq 'false') { return $false } }
    return $Default
}
function Get-StatsInt($Value, [int]$Min, [int]$Max, [int]$Default) {
    $d = 0.0
    if ($Value -is [bool] -or $null -eq $Value) { return $Default }
    if (-not [double]::TryParse([string]$Value, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d) -or [double]::IsNaN($d)) { return $Default }
    return [int][Math]::Max($Min, [Math]::Min($Max, [Math]::Round($d)))
}
# Host name or IP for the ping: letters, digits, dots, dashes, colons (IPv6). Nothing else ever reaches the network.
function Test-PingHost([string]$HostName) { return ([string]$HostName -match '^[A-Za-z0-9](?:[A-Za-z0-9.\-:]{0,251}[A-Za-z0-9])?$' -and [string]$HostName -notmatch '\.\.') }
function Test-ScreenKey([string]$Key) { return ([string]$Key -match '^\d{3,5}x\d{3,5}$') }

function New-StatsConfig($O = $null) {
    $msrc = Get-StatsProp $O 'metrics'
    $m = [ordered]@{}
    foreach ($k in $script:StatsMetrics.Keys) { $m[$k] = Get-StatsBool (Get-StatsProp $msrc $k) $script:StatsMetrics[$k] }
    $pos = New-Object psobject
    $psrc = Get-StatsProp $O 'pos'
    if ($null -ne $psrc -and $psrc -isnot [string] -and $psrc -isnot [ValueType] -and $psrc -isnot [array]) {
        $names = if ($psrc -is [Collections.IDictionary]) { @($psrc.Keys) } else { @($psrc.PSObject.Properties | ForEach-Object { $_.Name }) }
        foreach ($k in @($names | Select-Object -Last $script:StatsPosMax)) {
            if (-not (Test-ScreenKey $k)) { continue }
            $v = Get-StatsProp $psrc $k
            $pos | Add-Member -NotePropertyName $k -NotePropertyValue ([pscustomobject][ordered]@{ x = Get-StatsInt (Get-StatsProp $v 'x') 0 1000 0; y = Get-StatsInt (Get-StatsProp $v 'y') 0 1000 0 })
        }
    }
    $h = ([string](Get-StatsProp $O 'host')).Trim()
    # display order: known ids once each, the missing ones after them in the default order
    $ord = New-Object Collections.Generic.List[string]
    $osrc = Get-StatsProp $O 'order'
    if ($osrc -is [array] -or $osrc -is [Collections.IList]) { foreach ($k in @($osrc)) { $k = ([string]$k).ToLower(); if ($script:StatsMetrics.Contains($k) -and -not $ord.Contains($k)) { $ord.Add($k) } } }
    foreach ($k in $script:StatsMetrics.Keys) { if (-not $ord.Contains($k)) { $ord.Add($k) } }
    # per-metric colours (Custom style), thresholds and "only when worse than": known ids only, clean values
    $colors = New-Object psobject; $csrc = Get-StatsProp $O 'colors'
    $thr = New-Object psobject; $tsrc = Get-StatsProp $O 'thresholds'
    $worse = New-Object psobject; $wsrc = Get-StatsProp $O 'onlyWorse'
    foreach ($k in $script:StatsMetrics.Keys) {
        $c = [string](Get-StatsProp $csrc $k)
        if ($c -match '^#[0-9A-Fa-f]{6}$') { $colors | Add-Member -NotePropertyName $k -NotePropertyValue $c.ToUpper() }
        if ($k -in $script:StatsThresholdIds) {
            $t = Get-StatsProp $tsrc $k
            $wv = Get-StatsNum (Get-StatsProp $t 'warn'); $bv = Get-StatsNum (Get-StatsProp $t 'bad')
            if ($null -ne $wv -and $null -ne $bv) { $thr | Add-Member -NotePropertyName $k -NotePropertyValue ([pscustomobject][ordered]@{ warn = $wv; bad = $bv }) }
        }
        $wo = Get-StatsNum (Get-StatsProp $wsrc $k)
        if ($null -ne $wo -and $wo -gt 0 -and $k -notin 'clock', 'session') { $worse | Add-Member -NotePropertyName $k -NotePropertyValue $wo }
    }
    $res = [ordered]@{   # not $o: PowerShell names ignore case, $o would replace the parameter $O
        onlyRunning = Get-StatsBool (Get-StatsProp $O 'onlyRunning') $false
        layout      = Get-StatsChoice $O 'layout'
        shadow      = Get-StatsBool (Get-StatsProp $O 'shadow') $false   # 1 px hard text shadow (off: crisp text only)
        style       = $(if ([string](Get-StatsProp $O 'style') -in $script:StatsStyles) { ([string](Get-StatsProp $O 'style')).ToLower() } else { 'cohesive' })   # colour style (Monitor.cs PerfRenderer.Style)
        x           = Get-StatsInt (Get-StatsProp $O 'x') 0 1000 0
        y           = Get-StatsInt (Get-StatsProp $O 'y') 0 1000 0
        pos         = $pos
        host        = $(if (Test-PingHost $h) { $h } else { '1.1.1.1' })
        metrics     = [pscustomobject]$m
        order       = $ord.ToArray()
    }
    foreach ($k in 'labels', 'font', 'weight', 'align', 'sep', 'units', 'anchor') { $res[$k] = Get-StatsChoice $O $k }
    foreach ($k in $script:StatsRanges.Keys) { $r = $script:StatsRanges[$k]; $res[$k] = Get-StatsInt (Get-StatsProp $O $k) $r[0] $r[1] $r[2] }
    $rf = Get-StatsInt (Get-StatsProp $O 'refresh') 0 100000 1000
    $res.refresh = if ($rf -in $script:StatsRefresh) { $rf } else { $script:StatsRefresh[0] }
    $res.bg = Get-StatsBool (Get-StatsProp $O 'bg') $false                 # flat panel behind the numbers (off by default)
    $res.colors = $colors; $res.thresholds = $thr; $res.onlyWorse = $worse
    [pscustomobject]$res
}
function Get-StatsChoice($O, [string]$Name) {
    $v = Get-StatsProp $O $Name; $list = $script:StatsChoices[$Name]
    if ($v -is [string]) { foreach ($c in $list) { if ($c -ieq $v.Trim()) { return $c } } }
    return $list[0]
}
# A finite number (int or decimal, invariant), else $null.
function Get-StatsNum($Value) {
    if ($null -eq $Value -or $Value -is [bool]) { return $null }
    $d = 0.0
    if (-not [double]::TryParse(([string]$Value).Trim().Replace(',', '.'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $null }
    if ([double]::IsNaN($d) -or [double]::IsInfinity($d) -or [Math]::Abs($d) -gt 1e9) { return $null }
    return [Math]::Round($d, 2)
}

# The live config object, normalised once per run and kept in the settings (edits go straight into it).
function Get-StatsConfig {
    $s = $script:Store.settings
    $cur = Get-StatsProp $s 'statsOverlay'
    if (-not $script:StatsChecked -or $null -eq $cur -or $cur -isnot [pscustomobject] -or -not $cur.PSObject.Properties['metrics']) {
        $cfg = New-StatsConfig $cur
        # one-time: a colour picked before colour styles existed stays (style 'accent'); 'auto' becomes 'cohesive'
        if ($null -ne $cur -and $cur -is [pscustomobject] -and -not $cur.PSObject.Properties['style'] -and (Get-PerfLook $s).color -ne 'auto') { $cfg.style = 'accent' }
        Set-PerfSettingValue 'statsOverlay' $cfg
        $script:StatsChecked = $true
        return $cfg
    }
    return $cur
}

function Update-StatsHooks { if (Get-Command Update-StatsUi -ErrorAction SilentlyContinue) { Update-StatsUi } }

$script:StatsFields = @('onlyRunning', 'layout', 'host', 'shadow', 'style', 'labels', 'font', 'weight', 'align', 'sep', 'units', 'anchor', 'refresh', 'bg') + @($script:StatsRanges.Keys)
function Set-StatsField([string]$Name, $Value) {
    if ($Name -notin $script:StatsFields) { return }
    if ($Name -eq 'host' -and -not (Test-PingHost ([string]$Value))) { return }
    if ($Name -eq 'style') {
        if ([string]$Value -notin $script:StatsStyles) { return }
        # Accent with no colour picked yet: start from a calm sky blue so the swatches show a choice
        if ($Value -eq 'accent' -and (Get-PerfLook $script:Store.settings).color -eq 'auto') { Set-PerfSettingValue 'perfColor' $script:StatsAccentDefault }
    }
    $cfg = Get-StatsConfig
    $cfg.$Name = $Value
    Set-PerfSettingValue 'statsOverlay' (New-StatsConfig $cfg)     # clamp
    Save-Store
    Update-StatsHooks
}
function Set-StatsMetric([string]$Name, [bool]$On) {
    if (-not $script:StatsMetrics.Contains($Name)) { return }
    (Get-StatsConfig).metrics.$Name = $On
    Save-Store
    Update-StatsHooks
}
# Moves a metric up (-1) or down (+1) in the display order. Returns $true when it moved.
function Move-StatsMetric([string]$Name, [int]$Delta) {
    $cfg = Get-StatsConfig
    $l = New-Object Collections.Generic.List[string]; foreach ($k in @($cfg.order)) { $l.Add([string]$k) }
    $i = $l.IndexOf($Name); $j = $i + [Math]::Sign($Delta)
    if ($i -lt 0 -or $j -lt 0 -or $j -ge $l.Count) { return $false }
    $l[$i] = $l[$j]; $l[$j] = $Name
    $cfg.order = $l.ToArray()
    Save-Store; Update-StatsHooks
    return $true
}
function Set-StatsOrder([string[]]$Ids) {
    $cfg = Get-StatsConfig; $cfg.order = @($Ids)
    Set-PerfSettingValue 'statsOverlay' (New-StatsConfig $cfg)
    Save-Store; Update-StatsHooks
}
# Sub-objects keyed by metric: colors ('#RRGGBB', Custom style), thresholds ({ warn, bad }), onlyWorse (number).
function Set-StatsMetricPart([string]$Part, [string]$Name, $Value) {
    if (-not $script:StatsMetrics.Contains($Name) -or $Part -notin 'colors', 'thresholds', 'onlyWorse') { return }
    $cfg = Get-StatsConfig
    $bag = $cfg.$Part
    if ($bag.PSObject.Properties[$Name]) { $bag.PSObject.Properties.Remove($Name) }
    if ($null -ne $Value -and "$Value" -ne '') { $bag | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
    Set-PerfSettingValue 'statsOverlay' (New-StatsConfig $cfg)     # clean / clamp
    Save-Store; Update-StatsHooks
}
function Set-StatsMetricColor([string]$Name, [string]$Hex) { Set-StatsMetricPart 'colors' $Name $(if ($Hex -match '^#[0-9A-Fa-f]{6}$') { $Hex.ToUpper() } else { $null }) }
function Set-StatsThreshold([string]$Name, $Warn, $Bad) {
    $w = Get-StatsNum $Warn; $b = Get-StatsNum $Bad
    if ($null -eq $w -or $null -eq $b) { return $false }
    Set-StatsMetricPart 'thresholds' $Name ([pscustomobject][ordered]@{ warn = $w; bad = $b })
    return $true
}
function Clear-StatsThreshold([string]$Name) { Set-StatsMetricPart 'thresholds' $Name $null }
# Hide a metric until it gets worse than this (FPS / 1% low: drops below it). $null / 0 = always shown.
function Set-StatsOnlyWorse([string]$Name, $Value) { $v = Get-StatsNum $Value; Set-StatsMetricPart 'onlyWorse' $Name $(if ($null -ne $v -and $v -gt 0) { $v } else { $null }) }
# Threshold of a metric as used now: { Warn; Bad; Custom } (defaults from Monitor.cs at the screen's refresh rate).
function Get-StatsThreshold([string]$Name, [double]$Hz = 60) {
    $t = Get-StatsProp (Get-StatsConfig).thresholds $Name
    if ($t) { return [pscustomobject]@{ Warn = [double]$t.warn; Bad = [double]$t.bad; Custom = $true } }
    $d = if ('PerfRenderer' -as [type]) { [PerfRenderer]::DefaultThreshold($Name, $Hz) } else { $null }
    if ($null -eq $d) { return $null }
    [pscustomobject]@{ Warn = [double]$d[0]; Bad = [double]$d[1]; Custom = $false }
}
# Dragged on screen while a corner is used: that corner (or the nearest one) with the new distances.
function Save-StatsAnchor([int]$Corner, [int]$OffX, [int]$OffY) {
    $cfg = Get-StatsConfig
    $cfg.anchor = @('tl', 'tr', 'bl', 'br')[[Math]::Max(0, [Math]::Min(3, $Corner))]
    $cfg.offX = [Math]::Max(0, [Math]::Min(2000, $OffX)); $cfg.offY = [Math]::Max(0, [Math]::Min(2000, $OffY))
    Save-Store; Update-StatsHooks
}
function Get-StatsCornerIndex($Cfg = $null) { if (-not $Cfg) { $Cfg = Get-StatsConfig }; return [Array]::IndexOf(@('tl', 'tr', 'bl', 'br'), [string]$Cfg.anchor) }

# ---------- Profiles: 4 shipped looks + the player's own (settings.statsProfiles = [{ name; data }]) ----------
# A profile holds the numbers and the look (not the position, the ping server or the hotkey): data = stats fields + look.
$script:StatsProfileKeep = @('x', 'y', 'pos', 'host', 'anchor', 'offX', 'offY', 'onlyRunning')
$script:StatsProfileWords = @('Minimal', 'Competitive', 'Full', 'Streamer')   # i18n: keys#profile
$script:StatsPresetProfiles = [ordered]@{
    Minimal     = @{ cfg = @{ metrics = @{ fps = $true; ping = $true }; layout = 'horizontal'; labels = 'short'; style = 'mono'; units = 'normal'; sep = 'none'; bg = $false; weight = 'semibold'; font = 'Inter'; decimals = 0 }; look = @{ scale = 100; alpha = 100 } }
    Competitive = @{ cfg = @{ metrics = @{ fps = $true; low = $true; frametime = $true; ping = $true; jitter = $true; loss = $true }; layout = 'vertical'; labels = 'full'; style = 'cohesive'; units = 'normal'; sep = 'none'; bg = $false; weight = 'semibold'; font = 'Inter'; decimals = 0 }; look = @{ scale = 100; alpha = 100 } }
    Full        = @{ cfg = @{ metrics = @{ fps = $true; low = $true; frametime = $true; cpu = $true; gpu = $true; ram = $true; vram = $true; gputemp = $true; ping = $true; jitter = $true; loss = $true; down = $true; up = $true }; layout = 'grid'; labels = 'full'; style = 'cohesive'; units = 'normal'; sep = 'line'; bg = $true; bgAlpha = 55; bgRadius = 8; weight = 'semibold'; font = 'Inter'; decimals = 0 }; look = @{ scale = 90; alpha = 100 } }
    Streamer    = @{ cfg = @{ metrics = @{ fps = $true; cpu = $true; gpu = $true; ram = $true; clock = $true; session = $true }; layout = 'horizontal'; labels = 'icon'; style = 'gradient'; units = 'normal'; sep = 'dot'; bg = $true; bgAlpha = 50; bgRadius = 12; weight = 'semibold'; font = 'Inter'; decimals = 0 }; look = @{ scale = 110; alpha = 100 } }
}
function Get-StatsMyProfiles {
    $s = $script:Store.settings
    $out = @()
    foreach ($p in @(Get-StatsProp $s 'statsProfiles')) {
        $n = ([string](Get-StatsProp $p 'name')).Trim()
        if ($n -and $n.Length -le 32 -and (Get-StatsProp $p 'data')) { $out += [pscustomobject]@{ name = $n; data = (Get-StatsProp $p 'data') } }
    }
    return @($out | Select-Object -First $script:StatsProfileMax)
}
# Applies a profile (shipped name or one of mine): its numbers and look; position, server, hotkey stay.
function Use-StatsProfile([string]$Name) {
    $cfg = Get-StatsConfig
    $src = $null; $look = $null
    if ($script:StatsPresetProfiles.Contains($Name)) {
        $pp = $script:StatsPresetProfiles[$Name]
        $src = [pscustomobject]$pp.cfg; $look = $pp.look
        # a shipped profile lists only what it shows: every other metric goes off; the GPU temperature only where it exists
        $m = [ordered]@{}; foreach ($k in $script:StatsMetrics.Keys) { $m[$k] = [bool]$pp.cfg.metrics[$k] }
        if ($m.gputemp -and -not (Test-StatsGpuTemp)) { $m.gputemp = $false }
        $src.metrics = [pscustomobject]$m
        foreach ($k in 'colors', 'thresholds', 'onlyWorse') { if (-not $pp.cfg.ContainsKey($k)) { $src | Add-Member -NotePropertyName $k -NotePropertyValue (New-Object psobject) -Force } }
        foreach ($k in 'track', 'align') { if (-not $pp.cfg.ContainsKey($k)) { $src | Add-Member -NotePropertyName $k -NotePropertyValue $(if ($k -eq 'track') { 0 } else { 'auto' }) -Force } }
    } else {
        $p = @(Get-StatsMyProfiles | Where-Object { $_.name -eq $Name }) | Select-Object -First 1
        if (-not $p) { return $false }
        $src = Get-StatsProp $p.data 'cfg'; $look = Get-StatsProp $p.data 'look'
        if (-not $src) { return $false }
    }
    $merged = [ordered]@{}
    foreach ($pr in $cfg.PSObject.Properties) { $merged[$pr.Name] = $pr.Value }
    foreach ($pr in $src.PSObject.Properties) { if ($pr.Name -notin $script:StatsProfileKeep) { $merged[$pr.Name] = $pr.Value } }
    Set-PerfSettingValue 'statsOverlay' (New-StatsConfig ([pscustomobject]$merged))
    if ($look) {
        $sc = Get-StatsProp $look 'scale'; $al = Get-StatsProp $look 'alpha'; $co = Get-StatsProp $look 'color'
        if ($null -ne $sc) { Set-PerfSettingValue 'perfScale' (Get-StatsInt $sc 70 160 100) }
        if ($null -ne $al) { Set-PerfSettingValue 'perfAlpha' (Get-StatsInt $al 30 100 100) }
        if ($co -is [string] -and $co) { Set-PerfSettingValue 'perfColor' $co }
    }
    Save-Store; Update-StatsHooks
    return $true
}
# Saves the current numbers and look under a name (same name = replaced). $false: empty / too long / list full.
function Save-StatsProfile([string]$Name) {
    $Name = ([string]$Name).Trim()
    if (-not $Name -or $Name.Length -gt 32 -or $script:StatsPresetProfiles.Contains($Name)) { return $false }
    $cfg = Get-StatsConfig
    $c = [ordered]@{}; foreach ($pr in $cfg.PSObject.Properties) { if ($pr.Name -notin $script:StatsProfileKeep) { $c[$pr.Name] = $pr.Value } }
    $lv = Get-PerfLook $script:Store.settings
    $data = [pscustomobject]@{ cfg = (ConvertFrom-Json (ConvertTo-Json ([pscustomobject]$c) -Depth 6)); look = [pscustomobject]@{ color = [string]$lv.color; scale = [int]$lv.scale; alpha = [int]$lv.alpha } }
    $list = @(Get-StatsMyProfiles | Where-Object { $_.name -ne $Name })
    if ($list.Count -ge $script:StatsProfileMax) { return $false }
    Set-PerfSettingValue 'statsProfiles' @($list + [pscustomobject]@{ name = $Name; data = $data })
    Save-Store; Update-StatsHooks
    return $true
}
function Remove-StatsProfile([string]$Name) {
    $list = @(Get-StatsMyProfiles)
    $keep = @($list | Where-Object { $_.name -ne $Name })
    if ($keep.Count -eq $list.Count) { return $false }
    Set-PerfSettingValue 'statsProfiles' $keep
    Save-Store; Update-StatsHooks
    return $true
}
# GPU temperature source (NVIDIA nvml, no admin): probed once, never in tests / headless runs.
$script:StatsGpuTemp = $null
function Test-StatsGpuTemp {
    if ($null -eq $script:StatsGpuTemp) {
        $script:StatsGpuTemp = $false
        if (-not $script:Headless -and -not $env:TRYHARD_NO_NVML) { try { if ('PerfSampler' -as [type]) { $script:StatsGpuTemp = [bool][PerfSampler]::GpuTempAvailable() } } catch { } }
    }
    return [bool]$script:StatsGpuTemp
}
# Look (shared with the old monitor settings): colour 'auto' = green / amber / red by value.
function Set-StatsLook([string]$Name, $Value) {
    $map = @{ color = 'perfColor'; scale = 'perfScale'; alpha = 'perfAlpha' }
    if (-not $map.ContainsKey($Name)) { return }
    Set-PerfSettingValue $map[$Name] $Value
    Save-Store
    Update-StatsHooks
}

# ---------- Position (per screen resolution) ----------
function Get-ScreenKey {
    try { $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; return "$($b.Width)x$($b.Height)" } catch { return '' }
}
function Get-StatsPosition($Key = $null) {
    if ($null -eq $Key) { $Key = Get-ScreenKey }
    $Key = [string]$Key
    $cfg = Get-StatsConfig
    $p = if ($Key) { Get-StatsProp $cfg.pos $Key } else { $null }
    if ($p) { return [pscustomobject]@{ X = [int]$p.x; Y = [int]$p.y; Key = $Key; Saved = $true } }
    return [pscustomobject]@{ X = [int]$cfg.x; Y = [int]$cfg.y; Key = $Key; Saved = $false }
}
function Save-StatsPosition([int]$X, [int]$Y, $Key = $null) {
    if ($null -eq $Key) { $Key = Get-ScreenKey }
    $Key = [string]$Key
    $cfg = Get-StatsConfig
    $X = [Math]::Max(0, [Math]::Min(1000, $X)); $Y = [Math]::Max(0, [Math]::Min(1000, $Y))
    $cfg.x = $X; $cfg.y = $Y
    if (Test-ScreenKey $Key) {
        if ($cfg.pos.PSObject.Properties[$Key]) { $cfg.pos.PSObject.Properties.Remove($Key) }     # re-added last = most recent
        $cfg.pos | Add-Member -NotePropertyName $Key -NotePropertyValue ([pscustomobject][ordered]@{ x = $X; y = $Y })
        $names = @($cfg.pos.PSObject.Properties | ForEach-Object { $_.Name })
        for ($i = 0; $i -lt $names.Count - $script:StatsPosMax; $i++) { $cfg.pos.PSObject.Properties.Remove($names[$i]) }
    }
    Save-Store
    Update-StatsHooks
}
function Reset-StatsPosition { Save-StatsPosition 0 0 }
function Get-StatsPresetName([int]$X, [int]$Y) {
    foreach ($k in $script:StatsPresets.Keys) { if ($script:StatsPresets[$k][0] -eq $X -and $script:StatsPresets[$k][1] -eq $Y) { return $k } }
    return ''
}
function Set-StatsPreset([string]$Name) {
    if (-not $script:StatsPresets.Contains($Name)) { return $false }
    Save-StatsPosition $script:StatsPresets[$Name][0] $script:StatsPresets[$Name][1]
    return $true
}

# ---------- Show / hide / move (API for any page: Optimization, Overlays) ----------
function Show-StatsOverlay { Set-PerfMonitorOn $true }
function Hide-StatsOverlay { Set-PerfMonitorOn $false }
function Start-StatsMove { $script:StatsEdit = $true; Update-StatsHooks }
function Stop-StatsMove { if (-not $script:StatsEdit) { return }; $script:StatsEdit = $false; Update-StatsHooks }
function Test-StatsMoving { [bool]$script:StatsEdit }

# Should the window be on screen? Moving: always. Otherwise switched on and (anywhere, or the followed app runs).
function Test-StatsOverlayWanted([bool]$On = $false, $Running = $null) {
    if ($script:StatsEdit) { return $true }
    if (-not $On) { return $false }
    if (-not (Get-StatsConfig).onlyRunning) { return $true }
    if ($null -eq $Running) { $Running = Test-PerfTargetRunning }
    return [bool]$Running
}

function Test-StatsNetOn { $m = (Get-StatsConfig).metrics; return [bool]($m.ping -or $m.jitter -or $m.loss) }

# Network numbers (ping / jitter / loss), measured off the UI thread; $null = unknown.
function Get-NetSample([string]$HostName = '') {
    $o = [pscustomobject]@{ Ping = $null; Jitter = $null; Loss = $null; Host = '' }
    try {
        if (-not ('NetSampler' -as [type])) { return $o }
        if (-not (Test-PingHost $HostName)) { $HostName = (Get-StatsConfig).host }
        $o.Host = $HostName
        $v = [NetSampler]::Sample($HostName)
        if ($v[0] -ge 0) { $o.Ping = [double]$v[0] }
        if ($v[1] -ge 0) { $o.Jitter = [double]$v[1] }
        if ($v[2] -ge 0) { $o.Loss = [double]$v[2] }
    } catch { }
    return $o
}

function Get-StatsOverlayState {
    $cfg = Get-StatsConfig; $p = Get-StatsPosition; $t = Get-PerfTarget
    $w = $script:PerfOverlay
    [pscustomobject]@{
        On = [bool](Get-PerfOptions).Monitor; Moving = [bool]$script:StatsEdit
        Visible = [bool]($w -and -not $w.IsDisposed -and $w.Visible)
        OnlyRunning = [bool]$cfg.onlyRunning; Target = $t.Name; TargetProc = $t.Proc
        X = $p.X; Y = $p.Y; ScreenKey = $p.Key; Preset = (Get-StatsPresetName $p.X $p.Y)
        Metrics = $cfg.metrics; Host = $cfg.host; Layout = $cfg.layout
    }
}
