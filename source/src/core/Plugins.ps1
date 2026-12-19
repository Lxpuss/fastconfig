# Plugins: optional parts of FastConfig, in <app folder>\plugins\<id>\ (plugin.json, core\*.ps1, app\*.ps1).
# Only the plugins of src\core\PluginCatalog.ps1, at its version, from the pinned release asset or a file with the same SHA-256.
# Loading: src\core\TryhardService.ps1 (core files) and src\app\Actions.ps1 (app files) dot-source Get-PluginLoadList.
# A plugin installed or removed while FastConfig runs takes effect at the next start.

$script:PluginDir = $(if ($env:TRYHARD_PLUGINS) { $env:TRYHARD_PLUGINS } else { Join-Path $script:Root 'plugins' })
. (Join-Path $script:Root 'src\core\PluginCatalog.ps1')
$script:PluginMaxBytes = 20MB

function Get-PluginEntry([string]$Id) { foreach ($e in @($script:PluginCatalog)) { if ($e.Id -ceq $Id) { return $e } }; return $null }
function Get-PluginFolder([string]$Id) { Join-Path $script:PluginDir $Id }

# The manifest of a plugin folder, or $null when it is damaged: plain file names only, and every listed file there.
function Read-PluginManifest([string]$Dir) {
    try {
        $f = Join-Path $Dir 'plugin.json'
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return $null }
        $m = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json
        if (-not $m -or -not [string]$m.id -or -not [string]$m.version) { return $null }
        foreach ($layer in 'core', 'app') {
            foreach ($n in @($m.$layer)) {
                if ([string]$n -notmatch '^[A-Za-z0-9]{1,40}$' -or -not (Test-Path -LiteralPath (Join-Path $Dir "$layer\$n.ps1") -PathType Leaf)) { return $null }
            }
        }
        return $m
    } catch { return $null }
}

# 'installed' (right id and version) | 'stale' (another version, or damaged: it is not loaded) | 'none'
function Get-PluginState([string]$Id) {
    $e = Get-PluginEntry $Id
    if (-not $e) { return 'none' }
    $dir = Get-PluginFolder $Id
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return 'none' }
    $m = Read-PluginManifest $dir
    if ($m -and [string]$m.id -ceq $Id -and [string]$m.version -eq [string]$e.Version) { return 'installed' }
    return 'stale'
}

# The script files of every installed plugin for one layer, in the manifest's order.
function Get-PluginLoadList([ValidateSet('core', 'app')][string]$Layer) {
    foreach ($e in @($script:PluginCatalog)) {
        if ((Get-PluginState $e.Id) -ne 'installed') { continue }
        $dir = Get-PluginFolder $e.Id
        foreach ($n in @((Read-PluginManifest $dir).$Layer)) { Join-Path $dir "$Layer\$n.ps1" }
    }
}

function Get-BytesSha256([byte[]]$Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return -join ($sha.ComputeHash($Bytes) | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
}

# Unpacks a verified zip into $Dest. Refuses every entry that is not a plain script / manifest file inside $Dest.
function Expand-PluginZip([byte[]]$Bytes, [string]$Dest) {
    Add-Type -AssemblyName System.IO.Compression
    $base = [IO.Path]::GetFullPath($Dest).TrimEnd('\') + '\'
    $ms = New-Object IO.MemoryStream (, $Bytes)
    $zip = New-Object IO.Compression.ZipArchive($ms, [IO.Compression.ZipArchiveMode]::Read)
    try {
        $total = [long]0
        foreach ($en in $zip.Entries) {
            $name = ([string]$en.FullName) -replace '/', '\'
            if ($name.EndsWith('\')) { continue }
            if ($name -notmatch '^([A-Za-z0-9_-]+\\){0,3}[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*\.(ps1|json|md|txt)$') { throw "entry refused: $($en.FullName)" }
            $out = [IO.Path]::GetFullPath($base + $name)
            if (-not $out.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { throw "entry outside the folder: $($en.FullName)" }
            $total += $en.Length
            if ($total -gt $script:PluginMaxBytes) { throw 'the plugin is too big' }
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $out))
            $in = $en.Open()
            try { $fs = [IO.File]::Create($out); try { $in.CopyTo($fs) } finally { $fs.Dispose() } } finally { $in.Dispose() }
        }
    } finally { $zip.Dispose(); $ms.Dispose() }
}

# Installs <id> from a zip on this PC (a download, or "Install from file"). The bytes checked are the bytes unpacked.
# Returns { Ok, Message }. Nothing changes on disk unless the fingerprint matches and the content is a complete plugin.
function Install-PluginZip([string]$Id, [string]$ZipPath) {
    $r = [pscustomobject]@{ Ok = $false; Message = '' }
    $e = Get-PluginEntry $Id
    if (-not $e) { $r.Message = (Tx 'Unknown plugin.'); return $r }
    if ([string]$e.Sha256 -notmatch '^[0-9a-fA-F]{64}$') { $r.Message = (Tx 'This copy of FastConfig has no fingerprint for the plugin: it cannot check the file.'); return $r }
    $stage = Join-Path $script:PluginDir ".new-$Id"
    $old = Join-Path $script:PluginDir ".old-$Id"
    try {
        if (-not (Test-Path -LiteralPath $ZipPath -PathType Leaf)) { $r.Message = (Tx 'File not found.'); return $r }
        if ((Get-Item -LiteralPath $ZipPath).Length -gt $script:PluginMaxBytes) { $r.Message = (Tx 'This file is not the plugin of this version of FastConfig. Nothing was installed.'); return $r }
        $bytes = [IO.File]::ReadAllBytes($ZipPath)
        if ((Get-BytesSha256 $bytes) -ine [string]$e.Sha256) {
            Write-Log WARN "Plugin $Id : fingerprint mismatch, refused"
            $r.Message = (Tx 'This file is not the plugin of this version of FastConfig. Nothing was installed.'); return $r
        }
        [void][IO.Directory]::CreateDirectory($script:PluginDir)
        foreach ($d in $stage, $old) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force } }
        Expand-PluginZip $bytes $stage
        $m = Read-PluginManifest $stage
        if (-not $m -or [string]$m.id -cne $Id -or [string]$m.version -ne [string]$e.Version) { throw 'plugin.json does not match' }
        $dir = Get-PluginFolder $Id
        if (Test-Path -LiteralPath $dir) { Move-Item -LiteralPath $dir -Destination $old }
        try { Move-Item -LiteralPath $stage -Destination $dir }
        catch { if (Test-Path -LiteralPath $old) { Move-Item -LiteralPath $old -Destination $dir }; throw }
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction SilentlyContinue }
        Add-PluginWanted $Id
        Write-Log INFO "Plugin $Id $($e.Version) installed"
        $r.Ok = $true; $r.Message = (Tx 'Plugin installed.')
    } catch {
        Write-Log ERROR "Plugin $Id install: $($_.Exception.Message)"
        $r.Message = (Tx 'The plugin could not be installed: {0}' $_.Exception.Message)
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    }
    return $r
}

# ---------- which plugins the player has (settings.plugins), kept across updates ----------
function Get-PluginsWanted {
    $s = $script:Store.settings
    if (-not $s -or -not $s.PSObject.Properties['plugins']) { return @() }
    return @(@($s.plugins) | Where-Object { $_ -and (Get-PluginEntry ([string]$_)) })
}
function Add-PluginWanted([string]$Id) {
    if (-not $script:Store -or @(Get-PluginsWanted) -contains $Id) { return }
    $script:Store.settings | Add-Member -NotePropertyName plugins -NotePropertyValue ([object[]]@(@(Get-PluginsWanted) + $Id)) -Force
    Save-Store
}
function Remove-PluginWanted([string]$Id) {
    if (-not $script:Store) { return }
    $script:Store.settings | Add-Member -NotePropertyName plugins -NotePropertyValue ([object[]]@(Get-PluginsWanted | Where-Object { $_ -ne $Id })) -Force
    Save-Store
}
# Wanted but not loaded-ready: to (re)install. After an update the old folder is 'stale' until the new one is there.
function Get-PluginsMissing { @(Get-PluginsWanted | Where-Object { (Get-PluginState $_) -ne 'installed' }) }

# Did this player use Fortnite with a FastConfig that had it built in?
function Test-FortniteUser {
    try {
        if ($script:Store.snapshot) { return $true }
        if (Get-Command Get-SelectedGameIds -ErrorAction SilentlyContinue) { if (@(Get-SelectedGameIds) -contains 'fortnite') { return $true } }
        $s = $script:Store.settings
        if ($s.PSObject.Properties['activeAccount'] -and [string]$s.activeAccount) { return $true }
        foreach ($n in 'accounts', 'keypresets') { if (@(Get-ChildItem -LiteralPath (Join-Path $script:App.DataDir $n) -File -ErrorAction SilentlyContinue).Count) { return $true } }
    } catch { Write-Log WARN "Fortnite user check: $($_.Exception.Message)" }
    return $false
}

# Every start, after Initialize-GameProfiles. Once: someone who set FastConfig up before plugins existed and uses Fortnite
# gets the Fortnite plugin (installed by the app, Start-PluginAutoInstall). A new install gets nothing: the first run asks.
function Initialize-PluginChoices {
    $s = $script:Store.settings
    if (-not ($s.PSObject.Properties['pluginsMigrated'] -and $s.pluginsMigrated)) {
        if ((ConvertTo-FlagBool $s.firstRunDone $false) -and (Test-FortniteUser)) {
            Add-PluginWanted 'fortnite'
            Write-Log INFO 'Plugins: Fortnite was part of this setup: its plugin is to be installed'
        }
        $s | Add-Member -NotePropertyName pluginsMigrated -NotePropertyValue $true -Force
        Save-Store
    }
    # already on disk (installer, earlier install): remembered, so an update brings it back
    foreach ($e in @($script:PluginCatalog)) { if ((Get-PluginState $e.Id) -ne 'none') { Add-PluginWanted $e.Id } }
}

# Removes the plugin. Fortnite first gets its own settings back (file, rendering mode, Engine.ini); when that is not possible
# right now, nothing is removed. Returns { Ok, Message }.
function Uninstall-Plugin([string]$Id) {
    $r = [pscustomobject]@{ Ok = $false; Message = '' }
    if (-not (Get-PluginEntry $Id)) { $r.Message = (Tx 'Unknown plugin.'); return $r }
    try {
        if ($Id -eq 'fortnite') {
            if (Test-FortniteRunning) { $r.Message = (Tx 'Close Fortnite first: its own settings are put back before the plugin is removed.'); return $r }
            Reset-RendererChoice
            $d = Invoke-Deactivate @{}
            if ($script:Store.snapshot -or $script:Store.state.pendingRestore) { $r.Message = (Tx 'Fortnite''s settings could not be restored: the plugin stays. {0}' ($d.Messages -join '; ')); return $r }
            if ((Get-EngineMotionBlurState).State -eq 'On') {
                $m = Set-EngineMotionBlurOff $false
                if (-not $m.Ok) { $r.Message = $m.Message; return $r }
            }
        }
        $dir = Get-PluginFolder $Id
        if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
        Remove-PluginWanted $Id
        Write-Log INFO "Plugin $Id removed"
        $r.Ok = $true; $r.Message = (Tx 'Plugin removed. Your settings for it are kept.')
    } catch {
        Write-Log ERROR "Plugin $Id remove: $($_.Exception.Message)"
        $r.Message = (Tx 'The plugin could not be removed: {0}' $_.Exception.Message)
    }
    return $r
}

# ---------- download (worker thread; the pinned address only) ----------
# $script:PluginIO.Fetch runs on its own runspace and must be self-contained. Tests replace it with a local copy.
$script:PluginIO = @{
    Fetch = {
        param($Url, $Dest, $State)
        if (-not ('NetGate' -as [type]) -or -not [NetGate]::Try()) { throw 'offline' }   # src\native\NetGate.cs
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
        $rq = [Net.HttpWebRequest]::Create($Url); $rq.Timeout = 20000; $rq.ReadWriteTimeout = 20000; $rq.UserAgent = 'FastConfig-plugin'   # i18n-ok
        $rs = $rq.GetResponse()
        try {
            if ($rs.ResponseUri.Scheme -ne 'https') { throw 'not https' }
            $State.Total = [long]$rs.ContentLength
            $in = $rs.GetResponseStream(); $fs = [IO.File]::Create($Dest)
            try {
                $buf = New-Object byte[] 65536
                while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                    if ($State.Cancel) { throw 'cancelled' }
                    if (-not [NetGate]::Allowed) { throw 'offline' }
                    $fs.Write($buf, 0, $n); $State.Done += $n
                    if ($State.Done -gt 20MB) { throw 'too big' }
                }
            } finally { $fs.Dispose(); $in.Dispose() }
        } finally { $rs.Dispose() }
    }
}
$script:PluginJob = $null

# Starts the download of a plugin. { Ok, Message }; the caller then asks Step-PluginDownload until it returns a result.
function Start-PluginDownload([string]$Id) {
    $r = [pscustomobject]@{ Ok = $false; Message = '' }
    $e = Get-PluginEntry $Id
    if (-not $e) { $r.Message = (Tx 'Unknown plugin.'); return $r }
    if ($script:PluginJob) { $r.Message = (Tx 'A download is already running.'); return $r }
    if (-not (Test-NetAllowed)) { $r.Message = (Tx 'Internet is off for FastConfig: use "Install from file".'); return $r }
    if ([string]$e.Sha256 -notmatch '^[0-9a-fA-F]{64}$') { $r.Message = (Tx 'This copy of FastConfig has no fingerprint for the plugin: it cannot check the file.'); return $r }
    Sync-NetGate
    $dest = Join-Path ([IO.Path]::GetTempPath()) ("fastconfig-plugin-$Id-" + [guid]::NewGuid().ToString('N') + '.zip')
    $state = [hashtable]::Synchronized(@{ Done = [long]0; Total = [long]0; Cancel = $false })
    $ps = [powershell]::Create()
    [void]$ps.AddScript("`$ErrorActionPreference = 'Stop'; & { $($script:PluginIO.Fetch.ToString()) } `$args[0] `$args[1] `$args[2]").AddArgument([string]$e.Url).AddArgument($dest).AddArgument($state)   # i18n-ok
    $script:PluginJob = @{ Id = $Id; Ps = $ps; Async = $ps.BeginInvoke(); Dest = $dest; State = $state }
    $r.Ok = $true
    return $r
}
# $null while running (or nothing runs); else { Id, Ok, Message } once: the download is checked and installed.
function Step-PluginDownload {
    $j = $script:PluginJob
    if (-not $j -or -not $j.Async.IsCompleted) { return $null }
    $script:PluginJob = $null
    $out = [pscustomobject]@{ Id = $j.Id; Ok = $false; Message = '' }
    try {
        $err = $null
        try { [void]$j.Ps.EndInvoke($j.Async) } catch { $err = $_.Exception.InnerException.Message; if (-not $err) { $err = $_.Exception.Message } }
        if (-not $err -and $j.Ps.Streams.Error.Count) { $err = [string]$j.Ps.Streams.Error[0].Exception.Message }
        if ($err) {
            Write-Log WARN "Plugin $($j.Id) download: $err"
            $out.Message = (Tx 'Download failed. Check your connection, then try again.')
        } else {
            $x = Install-PluginZip $j.Id $j.Dest
            $out.Ok = $x.Ok; $out.Message = $x.Message
        }
    } finally {
        $j.Ps.Dispose()
        if (Test-Path -LiteralPath $j.Dest) { Remove-Item -LiteralPath $j.Dest -Force -ErrorAction SilentlyContinue }
    }
    return $out
}
function Stop-PluginDownload { $j = $script:PluginJob; if ($j) { $j.State.Cancel = $true } }
function Get-PluginText($Entry) { if ((Get-Command Get-UiLanguage -ErrorAction SilentlyContinue) -and (Get-UiLanguage) -eq 'fr') { return [string]$Entry.TextFr }; return [string]$Entry.Text }
function Get-PluginName($Entry) { if ((Get-Command Get-UiLanguage -ErrorAction SilentlyContinue) -and (Get-UiLanguage) -eq 'fr') { return [string]$Entry.NameFr }; return [string]$Entry.Name }
