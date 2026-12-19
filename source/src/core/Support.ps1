# "Support FastConfig": supporter codes (checked offline) and when the quiet reminder may show. Logic only, no window
# (the prompt and the Settings card are in src\app\Support.ps1; docs\SUPPORT.md). Dot-sourced by TryhardSwitch.ps1 and the
# tools; nothing runs when it is loaded.
#
# A code is  FC-XXXXX-XXXXXXXX : a 5 character id and an 8 character tag = the first 40 bits of
# HMAC-SHA256(secret, "FC1:" + id). Letters and digits without I, O, 0, 1 (so a code read aloud or typed from a picture
# survives). Honest limits: the secret is inside the app, so a determined person can extract it and make codes; and a code
# can be shared. This is a thank-you mechanism for friendly users, not a lock. Nothing in the app is locked behind it.

# ================== THE SECRET (change it here only) ==================
# Keep the same value in the owner's key file (outside the repository, never shipped) read by tools\Make-SupporterCode.ps1.
# Changing it makes every code made before stop working.
$script:SupportSecret = 'b313bc9198559ca928e4041f8d34a12a760f5961e0cd7e2feed139ccce558b54'
# ======================================================================

# ONE common code, accepted in addition to the personal ones (case and spaces around it do not matter). It equals the public
# Ko-fi handle, so it is guessable: it is a thank-you, not a lock. Rotate it by changing this constant (a saved old value then
# stops counting, because the saved code is checked again at every look).
$script:SupportCommonCode = 'lupussse'
# =====================================================================

$script:SupportAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'   # 32 symbols = 5 bits each
$script:SupportFirstLaunch = 3      # the reminder may show from the 3rd start
$script:SupportEveryDays = 7        # and then at most once every 7 days

# 5 bytes -> 8 symbols.
function ConvertTo-SupportSymbols([byte[]]$Bytes) {
    $acc = [uint64]0
    foreach ($b in $Bytes) { $acc = ($acc -shl 8) -bor [uint64]$b }
    $n = [int]($Bytes.Length * 8 / 5); $o = New-Object Text.StringBuilder
    for ($i = $n - 1; $i -ge 0; $i--) { [void]$o.Append($script:SupportAlphabet[[int](($acc -shr (5 * $i)) -band 31)]) }
    return $o.ToString()
}
# The 8 symbol tag of an id.
function Get-SupportTag([string]$Id, [string]$Secret = $script:SupportSecret) {
    $h = New-Object Security.Cryptography.HMACSHA256 (, [Text.Encoding]::UTF8.GetBytes([string]$Secret))
    try { $mac = $h.ComputeHash([Text.Encoding]::UTF8.GetBytes('FC1:' + $Id.ToUpperInvariant())) } finally { $h.Dispose() }
    return (ConvertTo-SupportSymbols ([byte[]]$mac[0..4]))
}
# What the player typed -> 'FC-XXXXX-XXXXXXXX', or $null when it cannot be a code (wrong length / symbols).
function ConvertTo-SupportCodeText($Text) {
    $t = ([string]$Text).ToUpperInvariant() -replace '[\s\-_]', ''
    if ($t.Length -gt 40) { return $null }
    if ($t.StartsWith('FC')) { $t = $t.Substring(2) }
    if ($t -notmatch '\A[A-HJ-NP-Z2-9]{13}\z') { return $null }
    return ('FC-{0}-{1}' -f $t.Substring(0, 5), $t.Substring(5))
}
# The common code: trimmed, case-insensitive, compared without stopping at the first difference.
function Test-SupportCommonCode($Text) {
    $a = ([string]$Text).Trim().ToLowerInvariant(); $b = ([string]$script:SupportCommonCode).Trim().ToLowerInvariant()
    if (-not $b -or $a.Length -ne $b.Length) { return $false }
    $diff = 0
    for ($i = 0; $i -lt $b.Length; $i++) { $diff = $diff -bor ([int][char]$a[$i] -bxor [int][char]$b[$i]) }
    return ($diff -eq 0)
}
# $true for the common code, or for a well formed personal code whose tag matches its id (compared without stopping at the first difference).
function Test-SupportCode($Text, [string]$Secret = $script:SupportSecret) {
    if (Test-SupportCommonCode $Text) { return $true }
    $c = ConvertTo-SupportCodeText $Text
    if (-not $c -or -not $Secret) { return $false }
    $id = $c.Substring(3, 5); $tag = $c.Substring(9)
    $want = Get-SupportTag $id $Secret
    $diff = 0
    for ($i = 0; $i -lt 8; $i++) { $diff = $diff -bor ([int][char]$want[$i] -bxor [int][char]$tag[$i]) }
    return ($diff -eq 0)
}
# A new code (the owner's tool). $Id: a fixed 5 symbol id (tests), else random.
function New-SupportCode([string]$Secret = $script:SupportSecret, [string]$Id = '') {
    if (-not $Id) {
        $b = New-Object byte[] 5; $r = [Security.Cryptography.RandomNumberGenerator]::Create(); try { $r.GetBytes($b) } finally { $r.Dispose() }
        $Id = -join (1..5 | ForEach-Object { $script:SupportAlphabet[[int]($b[$_ - 1] -band 31)] })
    }
    $Id = $Id.ToUpperInvariant()
    if ($Id -notmatch '\A[A-HJ-NP-Z2-9]{5}\z') { throw "Bad id: $Id" }
    return ('FC-{0}-{1}' -f $Id, (Get-SupportTag $Id $Secret))
}

# ---------- Is the feature on at all ----------
# Inactive and invisible while SUPPORT_URL is still the placeholder (src\core\Paths.ps1), like the update check.
function Test-SupportConfigured([string]$Url = [string]$script:SUPPORT_URL) {
    if (-not $Url -or $Url -match 'TODO') { return $false }
    return ($Url -match '\Ahttps://\S{4,500}\z')
}
# The page the Donate button opens (https only), or '' .
function Get-SupportUrl { if (Test-SupportConfigured) { return ([string]$script:SUPPORT_URL).Trim() }; return '' }

# ---------- Supporter state (settings.supportCode: the code itself, checked again at every look) ----------
function Test-Supporter {
    $s = if ($script:Store) { $script:Store.settings } else { $null }
    if (-not $s -or -not $s.PSObject.Properties['supportCode']) { return $false }
    return (Test-SupportCode ([string]$s.supportCode))
}
# $true and the code saved when it is good; the reminder is gone for good. Never throws on junk.
function Use-SupportCode($Text) {
    if (-not (Test-SupportCode $Text)) { return $false }
    $c = if (Test-SupportCommonCode $Text) { ([string]$script:SupportCommonCode).Trim().ToLowerInvariant() } else { ConvertTo-SupportCodeText $Text }
    $script:Store.settings.supportCode = $c
    Save-Store
    return $true
}

# ---------- When the reminder may show ----------
# Pure: every input is a parameter. Not before the 3rd start; then once, then at most every 7 days; never for a supporter, never
# while a game runs or FastConfig is Active, never while the feature is off (placeholder URL).
function Test-SupportDue([int]$Launches, [string]$LastShown, [bool]$Supporter, [bool]$InGame, [bool]$Active, [bool]$Configured, [datetime]$Now = [datetime]::Now) {
    if (-not $Configured -or $Supporter -or $InGame -or $Active) { return $false }
    if ($Launches -lt $script:SupportFirstLaunch) { return $false }
    if (-not $LastShown) { return $true }
    $d = [datetime]::MinValue
    if (-not [datetime]::TryParse($LastShown, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$d)) { return $true }   # unreadable = never shown
    $age = $Now - $d.ToLocalTime()
    if ($age.TotalDays -lt 0) { return ($age.TotalDays -lt -$script:SupportEveryDays) }   # a date in the future: only a nonsense one (more than a week ahead) counts as old
    return ($age.TotalDays -ge $script:SupportEveryDays)
}
# Is one of the known games running ($Names: process names without .exe)? The picked games, the supported list and the
# games Game safety knows by name. Any of them counts: the reminder never shows next to a game.
function Test-SupportGameRunning($Names) {
    $set = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($n in @($Names)) { if ($n) { [void]$set.Add((([string]$n) -replace '(?i)\.exe$', '')) } }
    if (-not $set.Count) { return $false }
    try {
        foreach ($g in @(@($script:GameCatalog) + @($script:GameListedAll))) { foreach ($e in @($g.exes)) { if ($e -and $set.Contains((([string]$e) -replace '(?i)\.exe$', ''))) { return $true } } }
        foreach ($k in @((Get-SafetyExeMap).Keys)) { if ($set.Contains([string]$k)) { return $true } }
        foreach ($id in @(Get-SelectedGameIds)) { if (Test-GameRunning (Get-GameInfo $id) $Names) { return $true } }
    } catch { }
    return $false
}
function Test-SupportDueNow($Names, [datetime]$Now = [datetime]::Now) {
    $s = $script:Store.settings
    $active = [bool]($script:Store.state -and $script:Store.state.active)
    return (Test-SupportDue ([int]$s.supportLaunches) ([string]$s.supportLastShown) (Test-Supporter) (Test-SupportGameRunning $Names) $active (Test-SupportConfigured) $Now)
}
# One start of the app counts (called once per start, by the app only).
function Register-SupportLaunch {
    $s = $script:Store.settings
    $s.supportLaunches = [Math]::Min(100000, [int]$s.supportLaunches + 1)
    Save-Store
}
function Set-SupportShown([datetime]$Now = [datetime]::Now) {
    $script:Store.settings.supportLastShown = $Now.ToString('o')
    Save-Store
}
