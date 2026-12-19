# Epic account switcher + Fortnite key presets. Logic only (no UI): the page is src\app\AccountsPage.ps1.
#
# How the account switch works: the Epic Games Launcher keeps its remembered login in its own settings file
# (%LOCALAPPDATA%\EpicGamesLauncher\Saved\Config\WindowsEditor\GameUserSettings.ini, sections [RememberMe] and [Offline]).
# Saving an account copies those two values (encrypted with the Windows user key, DPAPI: only this Windows user on this PC
# can read them back); switching writes them into the file while the launcher is closed. No password is ever read or typed.
# Fortnite's keys live in ClientSettings.Sav (opaque, encrypted by the game): saved / restored as a whole file.
# Tokens can expire or be revoked by Epic: then the launcher simply asks for a normal login once.

$script:KeysMagic = [Text.Encoding]::ASCII.GetBytes("FCKEYS1`0")   # 8 bytes at the start of a shared key preset file

function Get-AccountPaths {
    $epic = if ($env:TRYHARD_EPIC_INI) { $env:TRYHARD_EPIC_INI } else { Join-Path $env:LOCALAPPDATA 'EpicGamesLauncher\Saved\Config\WindowsEditor\GameUserSettings.ini' }
    $keys = if ($env:TRYHARD_KEYS_FILE) { $env:TRYHARD_KEYS_FILE } else { Join-Path $env:LOCALAPPDATA 'FortniteGame\Saved\Config\ClientSettings.Sav' }
    [pscustomobject]@{
        EpicIni = $epic; KeysFile = $keys
        AccDir = Join-Path $script:App.DataDir 'accounts'; AccIndex = Join-Path $script:App.DataDir 'accounts\index.json'
        KeyDir = Join-Path $script:App.DataDir 'keys'; KeyIndex = Join-Path $script:App.DataDir 'keys\index.json'
    }
}

# ---------- small helpers ----------
function Read-JsonList([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    try { $o = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($Path)); if ($null -eq $o) { return @() }; return @($o.items) } catch { return @() }
}
function Write-JsonList([string]$Path, $Items) {
    [void](New-Item -ItemType Directory -Force -Path (Split-Path $Path))
    $json = ConvertTo-Json -InputObject ([pscustomobject]@{ items = @($Items) }) -Depth 4 -Compress
    $tmp = "$Path.tmp"
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding $false)); Move-Item -LiteralPath $tmp -Destination $Path -Force
}
function Get-SafeFileId([string]$Name) {
    $s = ([string]$Name).Trim().ToLower() -replace '[^a-z0-9]+', '-'
    $s = $s.Trim('-'); if (-not $s) { $s = 'item' }; if ($s.Length -gt 40) { $s = $s.Substring(0, 40) }
    return $s
}
function Protect-Bytes([byte[]]$Data) { Add-Type -AssemblyName System.Security; [Security.Cryptography.ProtectedData]::Protect($Data, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser) }
function Unprotect-Bytes([byte[]]$Data) { Add-Type -AssemblyName System.Security; [Security.Cryptography.ProtectedData]::Unprotect($Data, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser) }

# ---------- ini sections (the launcher file keeps its comments, order and CRLF) ----------
function Get-SectionValue($Lines, [string]$Section, [string]$Key) {
    $in = $false
    foreach ($l in $Lines) {
        if ($l -match '^\[(.+)\]\s*$') { $in = ($Matches[1] -eq $Section); continue }
        if ($in -and $l.StartsWith("$Key=")) { return $l.Substring($Key.Length + 1) }
    }
    return $null
}
function Set-SectionValue($Lines, [string]$Section, [string]$Key, [string]$Value) {
    $out = New-Object Collections.Generic.List[string]; $in = $false; $done = $false; $seen = $false; $lastIn = -1
    foreach ($l in $Lines) {
        if ($l -match '^\[(.+)\]\s*$') {
            if ($in -and -not $done) { $out.Insert($lastIn + 1, "$Key=$Value"); $done = $true }   # key missing at the end of its section
            $in = ($Matches[1] -eq $Section); if ($in) { $seen = $true }
            $out.Add($l); if ($in) { $lastIn = $out.Count - 1 }; continue
        }
        if ($in -and -not $done -and $l.StartsWith("$Key=")) { $out.Add("$Key=$Value"); $done = $true; $lastIn = $out.Count - 1; continue }
        $out.Add($l); if ($in -and $l.Trim()) { $lastIn = $out.Count - 1 }
    }
    if ($in -and -not $done) { $out.Insert($lastIn + 1, "$Key=$Value"); $done = $true }
    if (-not $seen) { if ($out.Count -gt 0 -and $out[$out.Count - 1].Trim()) { $out.Add('') }; $out.Add("[$Section]"); $out.Add("$Key=$Value") }
    return , $out.ToArray()
}
function Write-EpicIni([string]$Path, $Lines) {
    $tmp = "$Path.fc.tmp"
    [IO.File]::WriteAllText($tmp, (($Lines -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $false)); Move-Item -LiteralPath $tmp -Destination $Path -Force
}

# ---------- Epic launcher ----------
function Test-EpicLauncherRunning { @(Get-Process -Name 'EpicGamesLauncher' -ErrorAction SilentlyContinue).Count -gt 0 }
function Stop-EpicLauncher {
    $ps = @(Get-Process -Name 'EpicGamesLauncher', 'EpicWebHelper' -ErrorAction SilentlyContinue)
    foreach ($p in $ps) { try { [void]$p.CloseMainWindow() } catch { } }
    $t = [Diagnostics.Stopwatch]::StartNew()
    while ($t.ElapsedMilliseconds -lt 4000 -and @(Get-Process -Name 'EpicGamesLauncher' -ErrorAction SilentlyContinue).Count -gt 0) { Wait-AccountMs 200 }
    foreach ($p in @(Get-Process -Name 'EpicGamesLauncher', 'EpicWebHelper' -ErrorAction SilentlyContinue)) { try { $p.Kill() } catch { } }
    Wait-AccountMs 400
}
# A wait that keeps the window painting while an activation runs ($script:Busy blocks a second one).
function Wait-AccountMs([int]$Ms) {
    $t = [Diagnostics.Stopwatch]::StartNew()
    while ($t.ElapsedMilliseconds -lt $Ms) { if ($script:Busy) { Invoke-UiPump }; Start-Sleep -Milliseconds 30 }
}
function Start-EpicLauncher {
    try {
        $exe = @("$env:LOCALAPPDATA\Epic Games\Launcher\EpicGamesLauncher.exe", "${env:ProgramFiles(x86)}\Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe", "${env:ProgramFiles(x86)}\Epic Games\Launcher\Portal\Binaries\Win32\EpicGamesLauncher.exe") | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1   # i18n-ok (paths)
        if ($exe) { Start-Process $exe; return $true }
        if ((Get-Command Test-EpicInstalled -ErrorAction SilentlyContinue) -and -not (Test-EpicInstalled)) { return $false }   # no handler: Windows would ask which app opens the link
        Start-Process 'com.epicgames.launcher://'; return $true
    } catch { Write-Log WARN "Epic launcher start: $($_.Exception.Message)"; return $false }
}

# ---------- accounts ----------
function Get-Accounts { @(Read-JsonList (Get-AccountPaths).AccIndex) }
function Get-ActiveAccountId { $s = $script:Store.settings; if ($s -and $s.PSObject.Properties['activeAccount']) { return [string]$s.activeAccount }; return '' }
function Set-ActiveAccountId([string]$Id) {
    $s = $script:Store.settings
    if ($null -eq $s.PSObject.Properties['activeAccount']) { $s | Add-Member -NotePropertyName activeAccount -NotePropertyValue $Id -Force } else { $s.activeAccount = $Id }
    Save-Store
}
# The new Epic Games Launcher (installed per user, data in %LOCALAPPDATA%\com.epicgames.eglv2) keeps its login in another,
# protected place that FastConfig does not touch: the old settings file no longer drives it, so switching is not offered.
function Test-EpicNewLauncher {
    if ($env:TRYHARD_EPIC_NEW) { return ($env:TRYHARD_EPIC_NEW -eq '1') }   # tests / QA
    if ($env:TRYHARD_EPIC_INI) { return $false }
    return [bool]((Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'com.epicgames.eglv2')) -and (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Epic Games\Launcher\EpicGamesLauncher.exe')))
}
function Get-EpicNewLauncherText { Tx 'Account switching does not work with the new Epic Games Launcher yet.' }

function Test-EpicSessionPresent {
    $p = Get-AccountPaths
    if (-not (Test-Path -LiteralPath $p.EpicIni)) { return $false }
    $d = Get-SectionValue ([IO.File]::ReadAllLines($p.EpicIni)) 'RememberMe' 'Data'   # i18n-ok
    return [bool]$d
}

# Saves the account the launcher is logged in to right now (and the current Fortnite keys with it).
function Save-EpicAccount([string]$Name) {
    $res = [pscustomobject]@{ Ok = $false; Message = '' }
    $n = ([string]$Name).Trim(); if ($n.Length -gt 30) { $n = $n.Substring(0, 30) }
    if (-not $n) { $res.Message = (Tx 'Give the account a name'); return $res }
    $p = Get-AccountPaths
    if (Test-EpicNewLauncher) { $res.Message = Get-EpicNewLauncherText; return $res }
    if (-not (Test-Path -LiteralPath $p.EpicIni)) { $res.Message = (Tx 'Epic Games Launcher settings not found. Sign in to the launcher once.'); return $res }
    try {
        $lines = [IO.File]::ReadAllLines($p.EpicIni)
        $rm = Get-SectionValue $lines 'RememberMe' 'Data'   # i18n-ok
        if (-not $rm) { $res.Message = (Tx 'No saved login in the launcher. Sign in with "Remember me" ticked, then try again.'); return $res }
        $blob = [pscustomobject]@{
            rememberData = $rm; rememberEnable = [string](Get-SectionValue $lines 'RememberMe' 'Enable'); offlineData = [string](Get-SectionValue $lines 'Offline' 'Data')   # i18n-ok
        }
        $id = Get-SafeFileId $n
        $items = @(Get-Accounts | Where-Object { $_.id -ne $id })
        [void](New-Item -ItemType Directory -Force -Path $p.AccDir)
        [IO.File]::WriteAllBytes((Join-Path $p.AccDir "$id.bin"), (Protect-Bytes ([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $blob -Compress)))))
        $hasKeys = $false
        if (Test-Path -LiteralPath $p.KeysFile) { Copy-Item -LiteralPath $p.KeysFile -Destination (Join-Path $p.AccDir "$id.keys") -Force; $hasKeys = $true }
        $items += [pscustomobject]@{ id = $id; name = $n; savedAt = (Get-Date).ToString('s'); hasKeys = $hasKeys }
        Write-JsonList $p.AccIndex $items
        Set-ActiveAccountId $id
        Write-Log INFO "Account saved: $id (keys: $hasKeys)"
        $res.Ok = $true; $res.Message = if ($hasKeys) { Tx 'Account "{0}" saved with its keys' $n } else { Tx 'Account "{0}" saved' $n }
    } catch { Write-Log ERROR "Save account: $($_.Exception.Message)"; $res.Message = (Tx 'Could not save the account (details in the log)') }
    return $res
}

# Who a launcher login belongs to, when it can be read: RememberMe Data is usually base64 JSON with the account's
# e-mail / display name. '' when it cannot be read (then nothing is compared).
function Get-EpicLoginIdentity([string]$Data) {
    if (-not $Data) { return '' }
    try {
        $j = ConvertFrom-Json -InputObject ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Data.Trim())))
        $o = $j | Select-Object -First 1   # the pipeline unrolls a JSON array (PowerShell 5 returns it as one object)
        foreach ($k in 'AccountId', 'Email', 'DisplayName', 'Name') {   # i18n-ok (JSON keys)
 if ($o -and $o.PSObject.Properties[$k] -and [string]$o.$k) { return ([string]$o.$k).ToLowerInvariant() } }
    } catch { }
    return ''
}

# Re-saves the login the launcher holds now ($Lines = its settings file) into saved account $Id, so a rotated token is
# not lost. Skipped when the login visibly belongs to someone else (signed in to another account by hand).
function Update-SavedAccountLogin([string]$Id, $Lines) {
    $p = Get-AccountPaths
    $bin = Join-Path $p.AccDir "$Id.bin"
    if (-not (Get-Accounts | Where-Object { $_.id -eq $Id })) { return $false }
    $rm = [string](Get-SectionValue $Lines 'RememberMe' 'Data')   # i18n-ok
    if (-not $rm) { return $false }
    try {
        if (Test-Path -LiteralPath $bin) {
            $old = ConvertFrom-Json -InputObject ([Text.Encoding]::UTF8.GetString((Unprotect-Bytes ([IO.File]::ReadAllBytes($bin)))))
            if ([string]$old.rememberData -eq $rm) { return $true }
            $a = Get-EpicLoginIdentity ([string]$old.rememberData); $b = Get-EpicLoginIdentity $rm
            if ($a -and $b -and $a -ne $b) { Write-Log WARN "Account $Id`: the launcher holds another account's login, saved login left as it was"; return $false }
        }
        $blob = [pscustomobject]@{
            rememberData = $rm; rememberEnable = [string](Get-SectionValue $Lines 'RememberMe' 'Enable'); offlineData = [string](Get-SectionValue $Lines 'Offline' 'Data')   # i18n-ok
        }
        [void](New-Item -ItemType Directory -Force -Path $p.AccDir)
        $tmp = "$bin.tmp"
        [IO.File]::WriteAllBytes($tmp, (Protect-Bytes ([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $blob -Compress)))))
        Move-Item -LiteralPath $tmp -Destination $bin -Force
        Write-Log INFO "Account $Id`: fresh login saved"
        return $true
    } catch { Write-Log WARN "Account $Id`: could not refresh the saved login: $($_.Exception.Message)"; return $false }
}

# Launcher restart behaviour (settings.accReopenLauncher, default on): after a switch the launcher is reopened, or left closed.
function Test-AccountReopenLauncher { $s = $script:Store.settings; if ($s -and $s.PSObject.Properties['accReopenLauncher']) { return [bool]$s.accReopenLauncher }; return $true }
function Set-AccountReopenLauncher([bool]$On) { Set-ModProp $script:Store.settings 'accReopenLauncher' ([bool]$On); Save-Store }
# Renames a saved account (the encrypted login file keeps its id; only the shown name changes).
function Rename-EpicAccount([string]$Id, [string]$Name) {
    $res = [pscustomobject]@{ Ok = $false; Message = '' }
    $n = ([string]$Name).Trim(); if ($n.Length -gt 30) { $n = $n.Substring(0, 30) }
    if (-not $n) { $res.Message = (Tx 'Give the account a name'); return $res }
    $items = @(Get-Accounts)
    if (-not ($items | Where-Object { $_.id -eq $Id })) { $res.Message = (Tx 'Unknown account'); return $res }
    if ($items | Where-Object { $_.id -ne $Id -and [string]$_.name -ieq $n }) { $res.Message = (Tx 'An account with this name exists'); return $res }
    foreach ($a in $items) { if ($a.id -eq $Id) { $a.name = $n } }
    Write-JsonList (Get-AccountPaths).AccIndex $items
    $res.Ok = $true; $res.Message = (Tx 'Account renamed to "{0}"' $n)
    return $res
}
function Remove-EpicAccount([string]$Id) {
    $p = Get-AccountPaths
    foreach ($ext in 'bin', 'keys') { Remove-Item -LiteralPath (Join-Path $p.AccDir "$Id.$ext") -Force -ErrorAction SilentlyContinue }
    Write-JsonList $p.AccIndex @(Get-Accounts | Where-Object { $_.id -ne $Id })
    if ((Get-ActiveAccountId) -eq $Id) { Set-ActiveAccountId '' }
}

# Switches the launcher (and the Fortnite keys) to a saved account. Fortnite must be closed; the launcher is closed and reopened.
function Switch-EpicAccount([string]$Id, [bool]$LaunchGame = $false) {
    $res = [pscustomobject]@{ Ok = $false; Message = '' }
    $p = Get-AccountPaths
    $acc = Get-Accounts | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    if (-not $acc) { $res.Message = (Tx 'Unknown account'); return $res }
    if (Test-EpicNewLauncher) { $res.Message = Get-EpicNewLauncherText; return $res }   # before the launcher is closed for nothing
    if (Test-FortniteRunning) { $res.Message = (Tx 'Close Fortnite first, then switch account.'); return $res }
    $binPath = Join-Path $p.AccDir "$Id.bin"
    if (-not (Test-Path -LiteralPath $binPath)) { $res.Message = (Tx 'Saved login file missing: save the account again.'); return $res }
    try {
        $blob = ConvertFrom-Json -InputObject ([Text.Encoding]::UTF8.GetString((Unprotect-Bytes ([IO.File]::ReadAllBytes($binPath)))))
    } catch { $res.Message = (Tx 'Could not decrypt the saved login (saved by another Windows user?). Save it again.'); return $res }
    try {
        # keys follow the account: the ones in use now go back to the account that was active
        $cur = Get-ActiveAccountId
        if ($cur -and $cur -ne $Id -and (Test-Path -LiteralPath $p.KeysFile) -and (Get-Accounts | Where-Object { $_.id -eq $cur })) {
            Copy-Item -LiteralPath $p.KeysFile -Destination (Join-Path $p.AccDir "$cur.keys") -Force
        }
        if (Test-EpicLauncherRunning) { Stop-EpicLauncher }
        # a launcher that would not close (run as administrator, busy updating) rewrites its settings when it exits and would
        # undo the switch: nothing is written, and the player is told
        if (Test-EpicLauncherRunning) { Write-Log WARN 'Switch account: the Epic launcher did not close'; $res.Message = (Tx 'The Epic Games Launcher did not close. Close it yourself, then switch account.'); return $res }
        $lines = if (Test-Path -LiteralPath $p.EpicIni) { [IO.File]::ReadAllLines($p.EpicIni) } else { @() }
        if (Test-Path -LiteralPath $p.EpicIni) { Copy-Item -LiteralPath $p.EpicIni -Destination "$($p.EpicIni).accounts-backup" -Force }
        # Epic rotates its login tokens while an account is in use: the account being left gets its fresh login saved now,
        # or switching back to it later would put an expired token back (and Epic would ask for a sign-in)
        if ($cur -and (Update-SavedAccountLogin $cur $lines) -and $cur -eq $Id) {
            # "switching" to the account already in use: keep its fresh login rather than the older saved one
            $blob = ConvertFrom-Json -InputObject ([Text.Encoding]::UTF8.GetString((Unprotect-Bytes ([IO.File]::ReadAllBytes($binPath)))))
        }
        $lines = Set-SectionValue $lines 'RememberMe' 'Enable' $(if ($blob.rememberEnable) { $blob.rememberEnable } else { 'True' })   # i18n-ok
        $lines = Set-SectionValue $lines 'RememberMe' 'Data' $blob.rememberData   # i18n-ok
        if ($blob.offlineData) { $lines = Set-SectionValue $lines 'Offline' 'Data' $blob.offlineData }   # i18n-ok
        Write-EpicIni $p.EpicIni $lines
        $withKeys = $false
        $kf = Join-Path $p.AccDir "$Id.keys"
        if (Test-Path -LiteralPath $kf) {
            $kb = Get-BackupFilePath $p.KeysFile
            if ((Test-Path -LiteralPath $p.KeysFile) -and -not (Test-Path -LiteralPath $kb)) { Copy-Item -LiteralPath $p.KeysFile -Destination $kb -Force }
            Copy-Item -LiteralPath $kf -Destination $p.KeysFile -Force; $withKeys = $true
        }
        Set-ActiveAccountId $Id
        $started = $true
        $reopen = Test-AccountReopenLauncher   # 'Launcher restart' module: reopen the launcher after a switch (default yes)
        if ($LaunchGame) { $started = Start-FortniteGame } elseif ($reopen) { $started = Start-EpicLauncher }
        Write-Log INFO "Account switched to $Id"
        $res.Ok = $true
        $res.Message = if (-not $reopen -and -not $LaunchGame) { if ($withKeys) { Tx 'Switched to "{0}" and keys. Open the Epic launcher when you are ready.' $acc.name } else { Tx 'Switched to "{0}". Open the Epic launcher when you are ready.' $acc.name } } elseif ($withKeys) {
            if (-not $started) { Tx 'Switched to "{0}" and keys (could not start Epic: open it yourself)' $acc.name } elseif ($LaunchGame) { Tx 'Switched to "{0}" and keys, Fortnite launching' $acc.name } else { Tx 'Switched to "{0}" and keys, Epic launcher opening' $acc.name }
        } else {
            if (-not $started) { Tx 'Switched to "{0}" (could not start Epic: open it yourself)' $acc.name } elseif ($LaunchGame) { Tx 'Switched to "{0}", Fortnite launching' $acc.name } else { Tx 'Switched to "{0}", Epic launcher opening' $acc.name }
        }
    } catch { Write-Log ERROR "Switch account: $($_.Exception.ToString())"; $res.Message = (Tx 'Could not switch account (details in the log)') }
    return $res
}

# ---------- key presets (ClientSettings.Sav as a whole file) ----------
function Get-KeyPresets { @(Read-JsonList (Get-AccountPaths).KeyIndex) }

function Save-KeyPreset([string]$Name) {
    $res = [pscustomobject]@{ Ok = $false; Message = '' }
    $n = ([string]$Name).Trim(); if ($n.Length -gt 30) { $n = $n.Substring(0, 30) }
    if (-not $n) { $res.Message = (Tx 'Give the preset a name'); return $res }
    $p = Get-AccountPaths
    if (-not (Test-Path -LiteralPath $p.KeysFile)) { $res.Message = (Tx 'Fortnite key file not found. Launch Fortnite once and close it.'); return $res }
    try {
        $id = Get-SafeFileId $n
        [void](New-Item -ItemType Directory -Force -Path $p.KeyDir)
        Copy-Item -LiteralPath $p.KeysFile -Destination (Join-Path $p.KeyDir "$id.sav") -Force
        $items = @(Get-KeyPresets | Where-Object { $_.id -ne $id }) + [pscustomobject]@{ id = $id; name = $n; savedAt = (Get-Date).ToString('s'); size = (Get-Item -LiteralPath $p.KeysFile).Length }
        Write-JsonList $p.KeyIndex $items
        $res.Ok = $true; $res.Message = (Tx 'Keys saved as "{0}"' $n)
    } catch { Write-Log ERROR "Save keys: $($_.Exception.Message)"; $res.Message = (Tx 'Could not save the keys (details in the log)') }
    return $res
}

# The game's key file is opaque, so the check is relative: a program, archive or empty block is refused, and when this PC's
# own key file starts with a tag (e.g. GVAS) the new one must start with the same tag.
function Test-KeyFileBytes([byte[]]$Data, [string]$Reference = '') {
    if ($null -eq $Data -or $Data.Length -lt 1024) { return $false }
    $head = [Text.Encoding]::ASCII.GetString($Data, 0, 4)
    if ($head.StartsWith('MZ') -or $head.StartsWith('PK')) { return $false }
    $nz = $false; for ($i = 0; $i -lt 1024; $i++) { if ($Data[$i] -ne 0) { $nz = $true; break } }
    if (-not $nz) { return $false }
    try {
        if ($Reference -and (Test-Path -LiteralPath $Reference -PathType Leaf)) {
            $fs = [IO.File]::OpenRead($Reference); $b = New-Object byte[] 4
            try { $n = $fs.Read($b, 0, 4) } finally { $fs.Dispose() }
            $tag = [Text.Encoding]::ASCII.GetString($b, 0, $n)
            if ($tag -cmatch '^[A-Z]{4}$' -and $head -cne $tag) { return $false }
        }
    } catch { }
    return $true
}

function Restore-KeyPreset([string]$Id) {
    $res = [pscustomobject]@{ Ok = $false; Message = '' }
    $p = Get-AccountPaths
    $k = Get-KeyPresets | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    $src = Join-Path $p.KeyDir "$Id.sav"
    if (-not $k -or -not (Test-Path -LiteralPath $src)) { $res.Message = (Tx 'Unknown key preset'); return $res }
    if (Test-FortniteRunning) { $res.Message = (Tx 'Close Fortnite first: it rewrites its keys when it closes.'); return $res }
    try {
        if (-not (Test-KeyFileBytes ([IO.File]::ReadAllBytes($src)) $p.KeysFile)) { $res.Message = (Tx 'This is not a Fortnite key file: nothing was changed'); return $res }
        $kb = Get-BackupFilePath $p.KeysFile
        if ((Test-Path -LiteralPath $p.KeysFile) -and -not (Test-Path -LiteralPath $kb)) { Copy-Item -LiteralPath $p.KeysFile -Destination $kb -Force }
        [void](New-Item -ItemType Directory -Force -Path (Split-Path $p.KeysFile))
        Copy-Item -LiteralPath $src -Destination $p.KeysFile -Force
        $res.Ok = $true; $res.Message = (Tx 'Keys "{0}" restored. Fortnite may re-sync its cloud copy at login.' $k.name)
    } catch { Write-Log ERROR "Restore keys: $($_.Exception.Message)"; $res.Message = (Tx 'Could not restore the keys (details in the log)') }
    return $res
}

function Remove-KeyPreset([string]$Id) {
    $p = Get-AccountPaths
    Remove-Item -LiteralPath (Join-Path $p.KeyDir "$Id.sav") -Force -ErrorAction SilentlyContinue
    Write-JsonList $p.KeyIndex @(Get-KeyPresets | Where-Object { $_.id -ne $Id })
}

# Share: one file (.fckeys) = magic + the raw key file. Importing checks the magic and a sane size, nothing is executed.
function Export-KeyPreset([string]$Id, [string]$Path) {
    $res = [pscustomobject]@{ Ok = $false; Message = '' }
    $p = Get-AccountPaths; $src = Join-Path $p.KeyDir "$Id.sav"
    if (-not (Test-Path -LiteralPath $src)) { $res.Message = (Tx 'Unknown key preset'); return $res }
    try {
        $data = [IO.File]::ReadAllBytes($src)
        $all = New-Object byte[] ($script:KeysMagic.Length + $data.Length)
        [Array]::Copy($script:KeysMagic, 0, $all, 0, $script:KeysMagic.Length); [Array]::Copy($data, 0, $all, $script:KeysMagic.Length, $data.Length)
        [IO.File]::WriteAllBytes($Path, $all)
        $res.Ok = $true; $res.Message = (Tx 'Key preset exported')
    } catch { $res.Message = (Tx 'Could not write the file: {0}' $_.Exception.Message) }
    return $res
}
function Import-KeyPreset([string]$Path, [string]$Name) {
    $res = [pscustomobject]@{ Ok = $false; Message = '' }
    try {
        if (-not (Test-Path -LiteralPath $Path)) { $res.Message = (Tx 'File not found'); return $res }
        $len = (Get-Item -LiteralPath $Path).Length
        if ($len -lt 1032 -or $len -gt 8MB) { $res.Message = (Tx 'This is not a FastConfig key preset (wrong size)'); return $res }
        $all = [IO.File]::ReadAllBytes($Path); $m = $script:KeysMagic
        for ($i = 0; $i -lt $m.Length; $i++) { if ($all[$i] -ne $m[$i]) { $res.Message = (Tx 'This is not a FastConfig key preset'); return $res } }
        $n = ([string]$Name).Trim(); if (-not $n) { $n = [IO.Path]::GetFileNameWithoutExtension($Path) }
        if ($n.Length -gt 30) { $n = $n.Substring(0, 30) }
        $p = Get-AccountPaths; $id = Get-SafeFileId $n
        [void](New-Item -ItemType Directory -Force -Path $p.KeyDir)
        $data = New-Object byte[] ($all.Length - $m.Length); [Array]::Copy($all, $m.Length, $data, 0, $data.Length)
        if (-not (Test-KeyFileBytes $data $p.KeysFile)) { $res.Message = (Tx 'This file does not hold Fortnite keys'); return $res }
        [IO.File]::WriteAllBytes((Join-Path $p.KeyDir "$id.sav"), $data)
        $items = @(Get-KeyPresets | Where-Object { $_.id -ne $id }) + [pscustomobject]@{ id = $id; name = $n; savedAt = (Get-Date).ToString('s'); size = $data.Length }
        Write-JsonList $p.KeyIndex $items
        $res.Ok = $true; $res.Message = (Tx 'Key preset "{0}" imported (not applied yet)' $n)
    } catch { Write-Log ERROR "Import keys: $($_.Exception.Message)"; $res.Message = (Tx 'Could not import the file') }
    return $res
}
