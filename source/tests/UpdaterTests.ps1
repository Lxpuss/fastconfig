# Update check and install (src\app\Updater.ps1): version compare, latest.json parsing, inactive with the placeholder URL,
# SHA256 mismatch refused, zip-slip refused, staging, the relaunch helper on temp folders. Dot-sourced by Run-Tests.ps1
# (Check, $tmp). Never uses the network (file:// and temp files only) and never touches the real data folder or app folder
# (TRYHARD_DATA is set by Run-Tests; the helper test copies between temp folders). No window is created.
Write-Host "Updater" -ForegroundColor Cyan
. (Join-Path $script:Root 'src\app\Updater.ps1')
$netWas = $script:Store.settings.netChoice; $script:Store.settings.netChoice = 'on'; Sync-NetGate   # these check the updater with the internet allowed ('No': tests\NetGateTests.ps1)
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$ut = Join-Path $tmp 'updater'; New-Item -ItemType Directory -Force -Path $ut | Out-Null

# ---- version compare ----
Check 'version: 0.9.1 < 0.9.10 (numeric, not text)' ((Compare-AppVersion '0.9.1' '0.9.10') -eq -1 -and (Compare-AppVersion '0.9.10' '0.9.1') -eq 1)
Check 'version: equal, missing part = 0, v prefix' ((Compare-AppVersion '0.9.1' '0.9.1') -eq 0 -and (Compare-AppVersion '0.9' '0.9.0') -eq 0 -and (Compare-AppVersion 'v1.0.0' '0.99.99') -eq 1)
Check 'version: not a version = $null' ($null -eq (Compare-AppVersion 'abc' '0.9.1') -and $null -eq (Compare-AppVersion '' '0.9.1') -and $null -eq (Compare-AppVersion '0.9.1-beta' '0.9.1') -and $null -eq (Compare-AppVersion '1.2.3.4.5' '1'))
Check 'newer: 0.9.2 / 0.9.10 newer than 0.9.1, 0.9.1 and 0.9.0 not' ((Test-UpdateNewer ([pscustomobject]@{ Version = '0.9.2' }) '0.9.1') -and (Test-UpdateNewer ([pscustomobject]@{ Version = '0.9.10' }) '0.9.1') -and -not (Test-UpdateNewer ([pscustomobject]@{ Version = '0.9.1' }) '0.9.1') -and -not (Test-UpdateNewer ([pscustomobject]@{ Version = '0.9.0' }) '0.9.1') -and -not (Test-UpdateNewer $null '0.9.1'))

# ---- latest.json ----
$sha = ('ab' * 32)
$good = '{"version":"0.9.2","zip":"https://example.invalid/FastConfig-0.9.2.zip","sha256":"' + $sha.ToUpper() + '","notes":"Fixes.\r\nMore."}'
$m = ConvertFrom-UpdateManifest $good
Check 'manifest: good one parsed (hash lower-cased, notes on one line)' ($m -and $m.Version -eq '0.9.2' -and $m.Zip -like 'https://*' -and $m.Sha256 -ceq $sha -and $m.Notes -eq 'Fixes. More.')
Check 'manifest: BOM tolerated' ($null -ne (ConvertFrom-UpdateManifest ([string][char]0xFEFF + $good)))
Check 'manifest: junk, empty, array, too big refused' ($null -eq (ConvertFrom-UpdateManifest 'nope') -and $null -eq (ConvertFrom-UpdateManifest '') -and $null -eq (ConvertFrom-UpdateManifest '[1,2]') -and $null -eq (ConvertFrom-UpdateManifest ('{"version":"1.0","x":"' + ('a' * 70000) + '"}')))
Check 'manifest: bad version / http zip / short hash / missing field refused' (
    $null -eq (ConvertFrom-UpdateManifest ($good -replace '0\.9\.2"', 'x.y"')) -and
    $null -eq (ConvertFrom-UpdateManifest ($good -replace 'https://', 'http://')) -and
    $null -eq (ConvertFrom-UpdateManifest ($good -replace $sha.ToUpper(), 'abcd')) -and
    $null -eq (ConvertFrom-UpdateManifest '{"version":"0.9.2"}'))
Check 'manifest: notes capped at 300' ((ConvertFrom-UpdateManifest ($good -replace 'Fixes\.\\r\\nMore\.', ('n' * 900))).Notes.Length -eq 300)

# ---- inactive while the placeholder is there ----
Check 'default URL is live: https, github.com/Lxpuss/fastconfig, latest.json, not the placeholder' ([string]$script:UpdateManifestUrl -match '^https://github\.com/Lxpuss/fastconfig/releases/latest/download/latest\.json$' -and (Test-UpdateConfigured $script:UpdateManifestUrl))
$liveUrl = $script:UpdateManifestUrl; $script:UpdateManifestUrl = 'https://github.com/OWNER/REPO/releases/latest/download/latest.json'   # placeholder, set in the test only
Check 'inactive: placeholder, empty, http, junk are not configured' (-not (Test-UpdateConfigured $script:UpdateManifestUrl) -and -not (Test-UpdateConfigured '') -and -not (Test-UpdateConfigured 'http://example.com/latest.json') -and -not (Test-UpdateConfigured 'ftp://x/y') -and (Test-UpdateConfigured 'https://example.com/latest.json') -and (Test-UpdateConfigured 'file:///C:/x/latest.json'))
$realStoreUpd = $script:Store; $script:Store = $null
Check 'inactive: automatic and manual check do nothing (no job, no state change)' (-not (Start-UpdateCheck) -and -not (Start-UpdateCheck -Force) -and $script:Upd.Status -eq 'idle' -and -not $script:Upd.Job -and -not $script:Upd.Timer)
Check 'inactive: no banner / card built, no status text' ($null -eq (Add-UpdateBanner $null) -and $null -eq (Add-UpdateCard $null) -and (Get-UpdateStatusText) -eq '')

$script:UpdateManifestUrl = $liveUrl
# ---- fixed date used below ----
$now = [datetime]'2026-12-09T12:00:00'

# ---- check worker on a local file (no network) ----
$jf = Join-Path $ut 'latest.json'; [IO.File]::WriteAllText($jf, $good)
$r = Invoke-UpdateWorker 'check' ([uri]$jf).AbsoluteUri '3000' ''
Check 'check worker: reads a file:// manifest' ($r.Ok -and (ConvertFrom-UpdateManifest $r.Text).Version -eq '0.9.2')
$r = Invoke-UpdateWorker 'check' ([uri](Join-Path $ut 'missing.json')).AbsoluteUri '3000' ''
Check 'check worker: missing file = Ok false, no exception' (-not $r.Ok)
$r = Invoke-UpdateWorker 'check' 'https://127.0.0.1:9/latest.json' '800' ''
Check 'check worker: refused connection = Ok false within the timeout (local port, no internet)' (-not $r.Ok)

# ---- stage worker: a real zip on disk, file:// URL ----
function New-TestZip([string]$Path, [hashtable]$Files) {
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
    $za = [IO.Compression.ZipFile]::Open($Path, 'Create')
    try { foreach ($k in $Files.Keys) { $e = $za.CreateEntry($k); $sw = New-Object IO.StreamWriter($e.Open()); $sw.Write([string]$Files[$k]); $sw.Dispose() } } finally { $za.Dispose() }
}
function Get-Sha([string]$f) { (Get-FileHash -Algorithm SHA256 -LiteralPath $f).Hash.ToLowerInvariant() }
$zip = Join-Path $ut 'ok.zip'
New-TestZip $zip @{ 'FastConfig/TryhardSwitch.ps1' = '# new'; 'FastConfig/src/app/a.ps1' = '# a'; 'FastConfig/FastConfig.exe' = 'MZ' }
$zurl = ([uri]$zip).AbsoluteUri
$w1 = Join-Path $ut 'work1'
$r = Invoke-UpdateWorker 'stage' $zurl (Get-Sha $zip) $w1
Check 'stage: good zip with one folder -> Ok, root = that folder, files there, package.zip removed' ($r.Ok -and $r.Code -eq 'ok' -and (Test-Path -LiteralPath (Join-Path $r.Root 'src\app\a.ps1')) -and $r.Root -like '*FastConfig' -and -not (Test-Path -LiteralPath (Join-Path $w1 'package.zip')))
Check 'stage: no Zone.Identifier stream left on extracted files' (-not (Get-Item -LiteralPath (Join-Path $r.Root 'TryhardSwitch.ps1') -Stream Zone.Identifier -ErrorAction SilentlyContinue))
$zid = Join-Path $ut 'zone.zip'
New-TestZip $zid @{ 'TryhardSwitch.ps1' = '# new'; 'src/x.ps1' = 'x' }
$w2 = Join-Path $ut 'work2'
$r2 = Invoke-UpdateWorker 'stage' ([uri]$zid).AbsoluteUri (Get-Sha $zid) $w2
Set-Content -LiteralPath (Join-Path $r2.Root 'src\x.ps1') -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3" -ErrorAction SilentlyContinue
Check 'stage: zip with files at its root is accepted' ($r2.Ok -and (Test-Path -LiteralPath (Join-Path $r2.Root 'TryhardSwitch.ps1')))
$w3 = Join-Path $ut 'work3'
$bad = Invoke-UpdateWorker 'stage' $zurl ('0' * 64) $w3
Check 'stage: hash mismatch rejected, nothing extracted, zip deleted' (-not $bad.Ok -and $bad.Code -eq 'hash' -and -not (Test-Path -LiteralPath (Join-Path $w3 'new')) -and -not (Test-Path -LiteralPath (Join-Path $w3 'package.zip')))
$bad = Invoke-UpdateWorker 'stage' $zurl '' $w3
Check 'stage: empty expected hash rejected' (-not $bad.Ok -and $bad.Code -eq 'hash')
$bad = Invoke-UpdateWorker 'stage' ([uri](Join-Path $ut 'nothing.zip')).AbsoluteUri (Get-Sha $zip) $w3
Check 'stage: download failure -> code download' (-not $bad.Ok -and $bad.Code -eq 'download')
$slip = Join-Path $ut 'slip.zip'
New-TestZip $slip @{ '../evil.txt' = 'x'; 'TryhardSwitch.ps1' = '#'; 'src/a.ps1' = '#' }
$bad = Invoke-UpdateWorker 'stage' ([uri]$slip).AbsoluteUri (Get-Sha $slip) $w3
Check 'stage: zip-slip path (../evil.txt) refused, nothing written outside' (-not $bad.Ok -and $bad.Code -eq 'extract' -and -not (Test-Path -LiteralPath (Join-Path $w3 'evil.txt')))
$nolay = Join-Path $ut 'nolayout.zip'
New-TestZip $nolay @{ 'readme.txt' = 'hi' }
$bad = Invoke-UpdateWorker 'stage' ([uri]$nolay).AbsoluteUri (Get-Sha $nolay) $w3
Check 'stage: zip that is not an app (no TryhardSwitch.ps1 + src) refused' (-not $bad.Ok -and $bad.Code -eq 'layout')
$notzip = Join-Path $ut 'notzip.zip'; [IO.File]::WriteAllText($notzip, 'this is not a zip')
$bad = Invoke-UpdateWorker 'stage' ([uri]$notzip).AbsoluteUri (Get-Sha $notzip) $w3
Check 'stage: right hash but not a zip -> extract error, no exception' (-not $bad.Ok -and $bad.Code -eq 'extract')

# ---- error texts are plain one-liners ----
Check 'error texts: one line each, say nothing was changed' (@('hash', 'extract', 'layout', 'download') | ForEach-Object { Get-UpdateErrorText $_ } | ForEach-Object { $_ -notmatch "[\r\n]" -and $_ -like '*Nothing was changed.' } | Where-Object { -not $_ } | Measure-Object | ForEach-Object { $_.Count -eq 0 })

# ---- relaunch helper, for real, on temp folders (hidden, waits for an already ended process) ----
$appT = Join-Path $ut 'app'; $stage = Join-Path $ut 'stage\root'; $work = Join-Path $ut 'stage'; $data = Join-Path $ut 'fakeappdata'
foreach ($d in @("$appT\src", "$stage\src", $data)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
[IO.File]::WriteAllText("$appT\TryhardSwitch.ps1", '# old'); [IO.File]::WriteAllText("$appT\src\old.ps1", 'old'); [IO.File]::WriteAllText("$appT\keep.txt", 'mine'); [IO.File]::WriteAllText("$data\data.json", '{"x":1}')
[IO.File]::WriteAllText("$stage\TryhardSwitch.ps1", '# new'); [IO.File]::WriteAllText("$stage\src\new.ps1", 'new')
$gone = Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList '/c exit 0' -WindowStyle Hidden -PassThru; $gone.WaitForExit()
$marker = Join-Path $ut 'relaunched.txt'
$cmd = Get-UpdateHelperCommand $gone.Id $stage $appT $work "$env:SystemRoot\System32\cmd.exe" "/c echo started> `"$marker`""
Check 'helper command: names the stage and the app folder, never the data folders' ($cmd -like "*$stage*" -and $cmd -like "*$appT*" -and $cmd -notmatch '\$env:APPDATA|TryhardSwitch\\bin|data\.json')
$enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
$hp = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $enc" -WindowStyle Hidden -PassThru
[void]$hp.WaitForExit(60000)
for ($i = 0; $i -lt 30 -and -not (Test-Path -LiteralPath $marker); $i++) { Start-Sleep -Milliseconds 200 }
Check 'helper: new files copied over the app folder, files it does not know are kept' ((Get-Content -Raw "$appT\TryhardSwitch.ps1") -eq '# new' -and (Test-Path "$appT\src\new.ps1") -and (Get-Content -Raw "$appT\keep.txt") -eq 'mine' -and (Test-Path "$appT\src\old.ps1"))
Check 'helper: data folder untouched, staging folder removed, app started again' ((Get-Content -Raw "$data\data.json") -eq '{"x":1}' -and -not (Test-Path -LiteralPath $work) -and (Test-Path -LiteralPath $marker))

# ---- Start-UpdateRelaunch: refuses a folder that is not an app, uses the replaceable launcher ----
$launched = @()
$oldIO = $script:UpdateIO.Launch; $oldRoot = $script:Root
$script:UpdateIO.Launch = { param($e, $a) $script:Launched += , @($e, $a) }; $script:Launched = @()
$script:Root = Join-Path $ut 'not-an-app'; New-Item -ItemType Directory -Force -Path $script:Root | Out-Null
Check 'relaunch: app folder without TryhardSwitch.ps1 refused, helper not started' (-not (Start-UpdateRelaunch $appT $work) -and $script:Launched.Count -eq 0)
$script:Root = $appT
Check 'relaunch: valid folders -> hidden powershell started once with an encoded command' ((Start-UpdateRelaunch $appT $work) -and $script:Launched.Count -eq 1 -and $script:Launched[0][1] -like '*-EncodedCommand *')
$script:UpdateIO.Launch = $oldIO; $script:Root = $oldRoot

# ---- flagged versions: manifest fields ----
$shaB = ('cd' * 32)
function New-Rel([string]$v) { '{"version":"' + $v + '","zip":"https://example.invalid/FastConfig-' + $v + '.zip","sha256":"' + $shaB + '","notes":"n' + $v + '"}' }
$fm = '{"version":"0.10.0","zip":"https://example.invalid/z.zip","sha256":"' + $sha + '","notes":"x",' +
    '"flagged":[{"version":"0.9.0","reason":"No automatic updates","severity":"minor","fixedIn":"0.9.1"},{"version":"v0.9.2","reason":"Can corrupt the screen mode","severity":"bug"},{"version":"0.9.3","reason":"Bad","severity":"security","fixedIn":"0.9.4"},{"version":"0.9.4","reason":"Odd grade","severity":"wat"}],' +
    '"releases":[' + (New-Rel '0.9.1') + ',' + (New-Rel '0.9.2') + ',' + (New-Rel '0.9.4') + ']}'
$f = ConvertFrom-UpdateManifest $fm
Check 'flagged: fields parsed, bug = major, security = extreme, unknown = major, v prefix dropped, fixedIn kept' ($f -and $f.Flagged.Count -eq 4 -and $f.Flagged[0].Severity -eq 'minor' -and $f.Flagged[0].FixedIn -eq '0.9.1' -and $f.Flagged[1].Severity -eq 'major' -and $f.Flagged[1].Version -eq '0.9.2' -and $f.Flagged[1].FixedIn -eq '' -and $f.Flagged[2].Severity -eq 'extreme' -and $f.Flagged[3].Severity -eq 'major' -and $f.Releases.Count -eq 3 -and $f.Releases[0].Notes -eq 'n0.9.1')
$old = ConvertFrom-UpdateManifest $good
Check 'flagged: an old four-field manifest still parses, with empty Flagged / Releases' ($old -and $old.Flagged.Count -eq 0 -and $old.Releases.Count -eq 0 -and $old.Version -eq '0.9.2')
$junkFlags = '{"version":"0.10.0","zip":"https://example.invalid/z.zip","sha256":"' + $sha + '","flagged":[1,"x",{"version":"nope","reason":"r"},{"reason":"no version"},null,{"version":"0.9.0","reason":"ok one","severity":"minor","fixedIn":"zzz"}],"releases":[{"version":"0.9.1","zip":"http://insecure/z.zip","sha256":"' + $shaB + '"},{"version":"0.9.1","zip":"https://e/z.zip","sha256":"short"},"x",5]}'
$jf2 = ConvertFrom-UpdateManifest $junkFlags
Check 'flagged: malformed flagged / releases entries dropped one by one, the manifest and the good entry kept (bad fixedIn -> empty)' ($jf2 -and $jf2.Flagged.Count -eq 1 -and $jf2.Flagged[0].Version -eq '0.9.0' -and $jf2.Flagged[0].FixedIn -eq '' -and $jf2.Releases.Count -eq 0)
$wrongType = ConvertFrom-UpdateManifest ('{"version":"0.10.0","zip":"https://e/z.zip","sha256":"' + $sha + '","flagged":"0.9.0","releases":{"a":1}}')
Check 'flagged: wrong types (string / object instead of arrays) ignored, manifest still good' ($wrongType -and $wrongType.Flagged.Count -eq 0 -and $wrongType.Releases.Count -eq 0)
Check 'flagged: reason cut at 200 and on one line' ((ConvertFrom-UpdateManifest ('{"version":"1.0","zip":"https://e/z.zip","sha256":"' + $sha + '","flagged":[{"version":"0.9.0","reason":"' + ('r' * 500) + '\nx"}]}')).Flagged[0].Reason.Length -eq 200)

# ---- version ordering across the 0.9 / 0.10 boundary ----
Check 'version: 0.9.0 < 0.9.1 < 0.10.0 and 0.10.0 > 0.9.99' ((Compare-AppVersion '0.9.0' '0.9.1') -eq -1 -and (Compare-AppVersion '0.9.1' '0.10.0') -eq -1 -and (Compare-AppVersion '0.10.0' '0.9.99') -eq 1 -and (Compare-AppVersion '0.10' '0.9.1') -eq 1)

# ---- the plan: what to offer ----
function Get-TestInfo([string]$latest, $flags, $rels) { [pscustomobject]@{ Version = $latest; Zip = 'https://e/l.zip'; Sha256 = $sha; Notes = 'ln'; Flagged = @($flags); Releases = @($rels) } }
function New-Flag([string]$v, [string]$sev = 'major', [string]$fix = '') { [pscustomobject]@{ Version = $v; Reason = 'It hurts'; Severity = $sev; FixedIn = $fix } }
function New-RelObj([string]$v) { [pscustomobject]@{ Version = $v; Zip = "https://e/$v.zip"; Sha256 = $shaB; Notes = "n$v" } }
$pl = Get-UpdatePlan $f '0.9.0'
Check 'plan: minor flagged = notice with ONE choice (the newest), Kind latest' ($pl.Flagged -and $pl.Severity -eq 'minor' -and $pl.Reason -eq 'No automatic updates' -and $pl.Choices.Count -eq 1 -and $pl.Choices[0].Version -eq '0.10.0' -and $pl.Choices[0].Kind -eq 'latest')
$pl = Get-UpdatePlan $f '0.9.2'
Check 'plan: major flagged, no fixedIn = next unflagged release above (0.9.2 -> skips flagged 0.9.3/0.9.4 -> latest 0.10.0 is the only one) ' ($pl.Flagged -and $pl.Severity -eq 'major' -and $pl.Choices.Count -eq 1 -and $pl.Choices[0].Version -eq '0.10.0')
$i2 = Get-TestInfo '0.10.0' @((New-Flag '0.9.0' 'major' '0.9.1')) @((New-RelObj '0.9.1'), (New-RelObj '0.9.5'))
$pl = Get-UpdatePlan $i2 '0.9.0'
Check 'plan: fixedIn (0.9.1) vs latest (0.10.0) = two choices, fix first' ($pl.Choices.Count -eq 2 -and $pl.Choices[0].Kind -eq 'fix' -and $pl.Choices[0].Version -eq '0.9.1' -and $pl.Choices[0].Zip -like '*0.9.1.zip' -and $pl.Choices[1].Kind -eq 'latest' -and $pl.Choices[1].Version -eq '0.10.0')
$i3 = Get-TestInfo '0.9.1' @((New-Flag '0.9.0' 'major' '0.9.1')) @()
$pl = Get-UpdatePlan $i3 '0.9.0'
Check 'plan: fixedIn is the latest = a single choice' ($pl.Choices.Count -eq 1 -and $pl.Choices[0].Version -eq '0.9.1')
$i4 = Get-TestInfo '0.10.0' @((New-Flag '0.9.0' 'major' '0.9.1')) @((New-RelObj '0.9.3'), (New-RelObj '0.9.2'))
$pl = Get-UpdatePlan $i4 '0.9.0'
Check 'plan: fixedIn not installable = the lowest release above (0.9.2), not the newest' ($pl.Choices.Count -eq 2 -and $pl.Choices[0].Version -eq '0.9.2' -and $pl.Choices[1].Version -eq '0.10.0')
$i5 = Get-TestInfo '0.10.0' @((New-Flag '0.9.0' 'major' ''), (New-Flag '0.9.1' 'major' '')) @((New-RelObj '0.9.1'), (New-RelObj '0.9.2'))
$pl = Get-UpdatePlan $i5 '0.9.0'
Check 'plan: a flagged release above is skipped (0.9.1 flagged -> 0.9.2)' ($pl.Choices[0].Version -eq '0.9.2' -and $pl.Choices.Count -eq 2)
$pl = Get-UpdatePlan (Get-TestInfo '0.10.0' @((New-Flag '0.9.0' 'major' '0.9.1')) @()) '0.9.0'
Check 'plan: fixedIn missing from releases and not latest, nothing else listed = only the latest' ($pl.Choices.Count -eq 1 -and $pl.Choices[0].Version -eq '0.10.0')
$pl = Get-UpdatePlan $i2 '0.9.7'
Check 'plan: unflagged OLD version = plain update to the newest only, not flagged (never nagged more)' (-not $pl.Flagged -and $pl.Choices.Count -eq 1 -and $pl.Choices[0].Version -eq '0.10.0' -and $pl.Choices[0].Kind -eq 'latest')
$pl = Get-UpdatePlan $i2 '0.10.0'
Check 'plan: running the newest = nothing; newer than the file = nothing' ((Get-UpdatePlan $i2 '0.10.0').Choices.Count -eq 0 -and (Get-UpdatePlan $i2 '0.11.0').Choices.Count -eq 0)
$pl = Get-UpdatePlan (Get-TestInfo '0.9.0' @((New-Flag '0.9.0' 'major' '')) @()) '0.9.0'
Check 'plan: flagged and nothing newer = notice, no choice' ($pl.Flagged -and $pl.Choices.Count -eq 0)
Check 'plan: null info / no Flagged property = harmless' ((Get-UpdatePlan $null '0.9.0').Choices.Count -eq 0 -and (Get-UpdatePlan ([pscustomobject]@{ Version = '0.9.2'; Zip = 'https://e/z'; Sha256 = $sha; Notes = '' }) '0.9.0').Choices.Count -eq 1)
Check 'plan: 0.9.0 flagged, 0.10.0 flagged-looking text is not a match for 0.9.0 (numeric match only)' (-not (Get-UpdatePlan (Get-TestInfo '0.11.0' @((New-Flag '0.10.0' 'major' '')) @()) '0.9.0').Flagged)

# ---- the check -> state -> install path, with fakes (no UI, no network, no real app folder, no real store file) ----
$saveDef = (Get-Command Save-Store -ErrorAction SilentlyContinue).ScriptBlock
$jobDef = (Get-Command Start-UpdateJob -ErrorAction SilentlyContinue).ScriptBlock
$oldApp = $script:App; $oldUi = $script:UI; $oldTemp = $env:TEMP; $oldTmp = $env:TMP
$oldLaunch = $script:UpdateIO.Launch; $oldQuit = $script:UpdateIO.Quit; $oldVis = $script:UpdateIO.Visible; $oldDelay = $script:UpdateIO.Delay; $oldRoot2 = $script:Root
function Save-Store { }
$script:JobArgs = @()
function Start-UpdateJob([string[]]$WorkerArgs, [int]$LimitSeconds, [scriptblock]$Done) { $script:JobArgs += , $WorkerArgs; $res = Invoke-UpdateWorker $WorkerArgs[0] $WorkerArgs[1] $WorkerArgs[2] $WorkerArgs[3]; & $Done $res }
$env:TEMP = $ut; $env:TMP = $ut
$script:UI = $null
$script:App = [pscustomobject]@{ Version = '0.9.0' }
$script:Root = $appT
$script:Launched = @(); $script:Quit = 0; $script:Delays = @()
$script:UpdateIO.Launch = { param($e, $a) $script:Launched += , @($e, $a) }
$script:UpdateIO.Quit = { $script:Quit++ }
$script:UpdateIO.Visible = { $true }
$script:UpdateIO.Delay = { param([int]$ms, [scriptblock]$a) $script:Delays += $ms; & $a }
$oldGame = $script:UpdateIO.GameRunning; $script:UpdateIO.GameRunning = { $false }
function New-UpdSettings { [pscustomobject]@{ updateCheckedAt = ''; updateLastResult = ''; updateManifest = ''; updateAuto = $false; updateAutoTried = ''; netChoice = 'on' } }
$script:Store = [pscustomobject]@{ settings = (New-UpdSettings); state = [pscustomobject]@{ active = $false } }
function Reset-Upd { $script:Store.settings = New-UpdSettings; $script:Upd = @{ Status = 'idle'; Info = $null; Plan = $null; Target = ''; AutoTried = $false; Auto = $false; Message = ''; Busy = $false; Manual = $false; Job = $null; Timer = $null }; $script:JobArgs = @(); $script:Launched = @(); $script:Quit = 0; $script:Delays = @() }
$zFix = Join-Path $ut 'fix.zip'; New-TestZip $zFix @{ 'FastConfig/TryhardSwitch.ps1' = '# fixed'; 'FastConfig/src/a.ps1' = '# a' }
$zNew = Join-Path $ut 'newest.zip'; New-TestZip $zNew @{ 'FastConfig/TryhardSwitch.ps1' = '# newest'; 'FastConfig/src/a.ps1' = '# a' }
function New-FlagManifest([string]$sev, [string]$fixSha) {
    $o = [ordered]@{ version = '0.10.0'; zip = ([uri]$zNew).AbsoluteUri; sha256 = (Get-Sha $zNew); notes = 'new'
        flagged = @([ordered]@{ version = '0.9.0'; reason = 'It can freeze the PC.'; severity = $sev; fixedIn = '0.9.1' })
        releases = @([ordered]@{ version = '0.9.1'; zip = ([uri]$zFix).AbsoluteUri; sha256 = $fixSha; notes = 'fix' }) }
    @{ Ok = $true; Text = ($o | ConvertTo-Json -Depth 5) }
}
try {
    # minor: info only, one choice, nothing installs, normal daily schedule
    Reset-Upd; Complete-UpdateCheck (New-FlagManifest 'minor' (Get-Sha $zFix))
    Check 'minor: available, notice text has the reason, ONE choice, no job, no quit, schedule = available (daily)' ($script:Upd.Status -eq 'available' -and (Test-UpdateNotice) -and $script:Upd.Plan.Choices.Count -eq 1 -and (Get-UpdateStatusText) -eq 'This version has a known problem: It can freeze the PC.' -and $script:JobArgs.Count -eq 0 -and $script:Quit -eq 0 -and $script:Store.settings.updateLastResult -eq 'available' -and (Get-UpdateChoiceLabels)[0] -eq 'Update' -and (Get-UpdateChoiceLabels)[1] -eq '')
    # major: notice, two choices with labels, never installs by itself, every launch
    Reset-Upd; Complete-UpdateCheck (New-FlagManifest 'major' (Get-Sha $zFix))
    $lb = Get-UpdateChoiceLabels
    Check 'major: two choices, exact button texts, nothing started on its own, checked again at every launch' ($script:Upd.Status -eq 'available' -and $script:Upd.Plan.Choices.Count -eq 2 -and $lb[0] -eq 'Update to 0.9.1' -and $lb[1] -eq 'Update to the latest (0.10.0)' -and $script:JobArgs.Count -eq 0 -and $script:Quit -eq 0 -and $script:Delays.Count -eq 0 -and $script:Store.settings.updateLastResult -eq 'available')
    [void](Start-UpdateInstall 'latest')
    Check 'major: click on "latest" stages the newest zip (hash checked), hands over to the helper once, then quits' ($script:JobArgs.Count -eq 1 -and $script:JobArgs[0][0] -eq 'stage' -and $script:JobArgs[0][1] -like '*newest.zip' -and $script:Launched.Count -eq 1 -and $script:Quit -eq 1 -and $script:Upd.Target -eq '0.10.0')
    Reset-Upd; Complete-UpdateCheck (New-FlagManifest 'major' (Get-Sha $zFix))
    [void](Start-UpdateInstall 'fix')
    Check 'major: click on "fix" stages 0.9.1 (not the newest)' ($script:JobArgs[0][1] -like '*fix.zip' -and $script:Upd.Target -eq '0.9.1' -and $script:Quit -eq 1)
    Reset-Upd; Complete-UpdateCheck (New-FlagManifest 'major' (Get-Sha $zFix))
    Check 'major: an unknown kind starts nothing' (-not (Start-UpdateInstall 'zzz') -and $script:JobArgs.Count -eq 0)
    # extreme: updates itself to the version just above, message first, 3 s when the window is visible
    Reset-Upd; Complete-UpdateCheck (New-FlagManifest 'extreme' (Get-Sha $zFix))
    Check 'extreme: installs by itself, the fix version (0.9.1) not the newest, after 3000 ms with a visible window, helper started, quit' ($script:Delays.Count -eq 1 -and $script:Delays[0] -eq 3000 -and $script:JobArgs.Count -eq 1 -and $script:JobArgs[0][1] -like '*fix.zip' -and $script:Launched.Count -eq 1 -and $script:Quit -eq 1 -and $script:Upd.AutoTried)
    $script:UpdateIO.Visible = { $false }
    Reset-Upd; Complete-UpdateCheck (New-FlagManifest 'extreme' (Get-Sha $zFix))
    Check 'extreme: no visible window = no wait' ($script:Delays.Count -eq 1 -and $script:Delays[0] -le 5 -and $script:Quit -eq 1)
    $script:UpdateIO.Visible = { $true }
    # the message text (set while waiting)
    Reset-Upd; $script:Upd.Plan = Get-UpdatePlan (ConvertFrom-UpdateManifest (New-FlagManifest 'extreme' 'ab' * 32).Text) '0.9.0'; $script:Upd.Info = $true; $script:Upd.Status = 'available'; $script:Upd.Auto = $true
    Check 'extreme: message = "Updating because this version has a serious problem: <reason>."' ((Get-UpdateStatusText) -eq 'Updating because this version has a serious problem: It can freeze the PC.')
    # extreme with a wrong hash: stay put, no restart, major-style notice with the reason and the error, both choices still there, not retried
    Reset-Upd; Complete-UpdateCheck (New-FlagManifest 'extreme' ('0' * 64))
    $txt = Get-UpdateStatusText
    Check 'extreme + bad SHA256: nothing launched, no quit, notice kept with the reason and the error, choices still offered' ($script:Quit -eq 0 -and $script:Launched.Count -eq 0 -and -not $script:Upd.Busy -and -not $script:Upd.Auto -and (Test-UpdateNotice) -and $txt -like 'This version has a known problem: It can freeze the PC.*damaged*' -and $script:Upd.Plan.Choices.Count -eq 2)
    Complete-UpdateCheck (New-FlagManifest 'extreme' ('0' * 64))
    Check 'extreme: not retried in the same session after a failure' ($script:JobArgs.Count -eq 1 -and $script:Quit -eq 0)
    # extreme while a profile is Active: refused politely, notice stays
    Reset-Upd; $script:Store.state.active = $true; Complete-UpdateCheck (New-FlagManifest 'extreme' (Get-Sha $zFix)); $script:Store.state.active = $false
    Check 'extreme while Active: no install, no quit, notice stays' ($script:JobArgs.Count -eq 0 -and $script:Quit -eq 0 -and (Test-UpdateNotice) -and -not $script:Upd.Busy)
    # unflagged old version: plain update, no auto, not urgent
    $script:App = [pscustomobject]@{ Version = '0.9.7' }
    Reset-Upd; Complete-UpdateCheck (New-FlagManifest 'extreme' (Get-Sha $zFix))
    Check 'unflagged old version: plain "Update 0.10.0 available", no notice, nothing automatic, daily schedule' ($script:Upd.Status -eq 'available' -and -not (Test-UpdateNotice) -and (Get-UpdateStatusText) -eq 'Update 0.10.0 available' -and $script:JobArgs.Count -eq 0 -and $script:Delays.Count -eq 0 -and $script:Store.settings.updateLastResult -eq 'available')
    # a manifest that does not flag me and is not newer: up to date, silent
    $script:App = [pscustomobject]@{ Version = '0.10.0' }
    Reset-Upd; Complete-UpdateCheck (New-FlagManifest 'extreme' (Get-Sha $zFix))
    Check 'up to date: status current, nothing offered' ($script:Upd.Status -eq 'current' -and -not $script:Upd.Plan)
    # garbage answer: silent
    Reset-Upd; Complete-UpdateCheck @{ Ok = $true; Text = 'nope' }
    Check 'garbage answer: idle, silent, nothing started' ($script:Upd.Status -eq 'idle' -and $script:JobArgs.Count -eq 0 -and $script:Quit -eq 0)

    # ---- 'Install updates automatically' and the pending update kept across starts ----
    $script:App = [pscustomobject]@{ Version = '0.9.0' }
    function New-Plain { @{ Ok = $true; Text = ([ordered]@{ version = '0.10.0'; zip = ([uri]$zNew).AbsoluteUri; sha256 = (Get-Sha $zNew); notes = 'new' } | ConvertTo-Json) } }
    Reset-Upd; $script:Store.settings.updateAuto = $true; Complete-UpdateCheck (New-Plain)
    Check 'auto on: a newer version installs by itself (hash checked, helper once, quit), message "Updating...", target written first' ($script:JobArgs.Count -eq 1 -and $script:JobArgs[0][1] -like '*newest.zip' -and $script:Launched.Count -eq 1 -and $script:Quit -eq 1 -and $script:Store.settings.updateAutoTried -eq '0.10.0')
    $keep = $script:Store.settings
    Reset-Upd; $script:Store.settings = $keep; Complete-UpdateCheck (New-Plain)
    Check 'auto on, restarted still old (the copy failed): never tried again, the banner stays' ($script:JobArgs.Count -eq 0 -and $script:Quit -eq 0 -and $script:Upd.Status -eq 'available' -and (Get-UpdateStatusText) -eq 'Update 0.10.0 available')
    Reset-Upd; Complete-UpdateCheck (New-Plain)
    Check 'auto off: banner only, manifest kept' ($script:JobArgs.Count -eq 0 -and $script:Upd.Status -eq 'available' -and $script:Store.settings.updateManifest -like '*0.10.0*')
    $keep = $script:Store.settings
    Reset-Upd; $script:Store.settings = $keep
    Check 'next start: the found update is back before any answer (offline too)' ((Restore-UpdatePending) -and $script:Upd.Status -eq 'available' -and $script:Upd.Info.Version -eq '0.10.0' -and $script:JobArgs.Count -eq 0)
    Complete-UpdateCheck @{ Ok = $false; Text = '' }
    Check 'next start, check fails: the update stays offered' ($script:Upd.Status -eq 'available' -and $script:Upd.Info.Version -eq '0.10.0' -and $script:Store.settings.updateManifest)
    $script:App = [pscustomobject]@{ Version = '0.10.0' }
    Reset-Upd; $script:Store.settings = $keep
    Check 'once updated: the kept update is forgotten' (-not (Restore-UpdatePending) -and -not $script:Upd.Info -and $script:Store.settings.updateManifest -eq '')
    $script:App = [pscustomobject]@{ Version = '0.9.0' }
    Reset-Upd; $script:Store.settings.updateAuto = $true; $script:Store.state.active = $true; Complete-UpdateCheck (New-Plain); $script:Store.state.active = $false
    Check 'auto on while Active: nothing installed, not marked as tried, banner' ($script:JobArgs.Count -eq 0 -and $script:Quit -eq 0 -and -not $script:Store.settings.updateAutoTried -and $script:Upd.Status -eq 'available')
    Reset-Upd; $script:Store.settings.updateAuto = $true; $script:UpdateIO.GameRunning = { $true }; Complete-UpdateCheck (New-Plain); $script:UpdateIO.GameRunning = { $false }
    Check 'auto on while a game runs: nothing installed, not marked as tried' ($script:JobArgs.Count -eq 0 -and $script:Quit -eq 0 -and -not $script:Store.settings.updateAutoTried)
    Reset-Upd; $script:Store.settings.updateAuto = $true
    $script:UpdateIO.Delay = { param([int]$ms, [scriptblock]$a) $script:UpdateIO.GameRunning = { $true }; & $a }
    Complete-UpdateCheck (New-Plain)
    Check 'auto on, a game starts during the notice: nothing downloaded' ($script:JobArgs.Count -eq 0 -and $script:Quit -eq 0)
    $script:UpdateIO.GameRunning = { $false }; $script:UpdateIO.Delay = { param([int]$ms, [scriptblock]$a) $script:Delays += $ms; & $a }
    New-Item -ItemType Directory -Force -Path (Join-Path $appT 'tests') | Out-Null
    Reset-Upd; $script:Store.settings.updateAuto = $true; Complete-UpdateCheck (New-Plain)
    Check 'auto on in a source tree (a tests folder): never overwrites it' ($script:JobArgs.Count -eq 0 -and $script:Quit -eq 0)
    Remove-Item -LiteralPath (Join-Path $appT 'tests') -Recurse -Force
} finally {
    if ($saveDef) { Set-Item Function:\Save-Store $saveDef } else { Remove-Item Function:\Save-Store -ErrorAction SilentlyContinue }
    if ($jobDef) { Set-Item Function:\Start-UpdateJob $jobDef } else { Remove-Item Function:\Start-UpdateJob -ErrorAction SilentlyContinue }
    $env:TEMP = $oldTemp; $env:TMP = $oldTmp; $script:App = $oldApp; $script:UI = $oldUi; $script:Root = $oldRoot2
    $script:UpdateIO.GameRunning = $oldGame
    $script:UpdateIO.Launch = $oldLaunch; $script:UpdateIO.Quit = $oldQuit; $script:UpdateIO.Visible = $oldVis; $script:UpdateIO.Delay = $oldDelay
    $script:Upd = @{ Status = 'idle'; Info = $null; Plan = $null; Target = ''; AutoTried = $false; Auto = $false; Message = ''; Busy = $false; Manual = $false; Job = $null; Timer = $null }
}

# ---- importance: small updates are quiet ----
Check 'importance: small / normal / missing / unknown parsed (default normal)' ((ConvertFrom-UpdateManifest ($good -replace '"notes"', '"importance":"small","notes"')).Importance -eq 'small' -and (ConvertFrom-UpdateManifest $good).Importance -eq 'normal' -and (ConvertFrom-UpdateManifest ($good -replace '"notes"', '"importance":"huge","notes"')).Importance -eq 'normal')
$smallInfo = ConvertFrom-UpdateManifest ($good -replace '"notes"', '"importance":"small","notes"')
$ps1 = Get-UpdatePlan $smallInfo '0.9.1'; $pn1 = Get-UpdatePlan (ConvertFrom-UpdateManifest $good) '0.9.1'
Check 'importance: small plan = Small with the newest as the one choice; normal plan unchanged (not small)' ($ps1.Small -and $ps1.Choices.Count -eq 1 -and -not $pn1.Small -and $pn1.Choices.Count -eq 1)
$smallFlag = ConvertFrom-UpdateManifest ('{"version":"0.9.2","importance":"small","zip":"https://e/z.zip","sha256":"' + $sha + '","flagged":[{"version":"0.9.1","reason":"Bad","severity":"minor"}]}')
Check 'importance: a flagged installed version overrides small (flagged plan, not Small)' ((Get-UpdatePlan $smallFlag '0.9.1').Flagged -and -not (Get-UpdatePlan $smallFlag '0.9.1').Small)
$oldApp3 = $script:App; $oldUi3 = $script:UI; $saveDef3 = (Get-Command Save-Store -ErrorAction SilentlyContinue).ScriptBlock
function Save-Store { }
$script:App = [pscustomobject]@{ Version = '0.9.1' }; $script:UI = $null
$script:Store = [pscustomobject]@{ settings = [pscustomobject]@{ updateCheckedAt = ''; updateLastResult = ''; netChoice = 'on' }; state = [pscustomobject]@{ active = $false } }
try {
    $script:Upd = @{ Status = 'idle'; Info = $null; Plan = $null; Target = ''; AutoTried = $false; Auto = $false; Message = ''; Busy = $false; Manual = $false; Job = $null; Timer = $null }
    Complete-UpdateCheck @{ Ok = $true; Text = ($good -replace '"notes"', '"importance":"small","notes"') }
    Check 'small: available, quiet text "Small update available: 0.9.2", schedule stays daily' ($script:Upd.Status -eq 'available' -and (Test-UpdateSmall) -and (Get-UpdateStatusText) -eq 'Small update available: 0.9.2' -and $script:Store.settings.updateLastResult -eq 'available')
    Complete-UpdateCheck @{ Ok = $true; Text = $good }
    Check 'normal: "Update 0.9.2 available", not small' (-not (Test-UpdateSmall) -and (Get-UpdateStatusText) -eq 'Update 0.9.2 available')
    $flagText = '{"version":"0.9.2","importance":"small","zip":"https://e/z.zip","sha256":"' + $sha + '","flagged":[{"version":"0.9.1","reason":"Bad","severity":"minor"}]}'
    Complete-UpdateCheck @{ Ok = $true; Text = $flagText }
    Check 'flagged + small: notice shown (not small)' ((Test-UpdateNotice) -and -not (Test-UpdateSmall) -and (Get-UpdateStatusText) -like 'This version has a known problem: Bad.')
} finally {
    if ($saveDef3) { Set-Item Function:\Save-Store $saveDef3 } else { Remove-Item Function:\Save-Store -ErrorAction SilentlyContinue }
    $script:App = $oldApp3; $script:UI = $oldUi3
    $script:Upd = @{ Status = 'idle'; Info = $null; Plan = $null; Target = ''; AutoTried = $false; Auto = $false; Message = ''; Busy = $false; Manual = $false; Job = $null; Timer = $null }
}
$mzs = Join-Path $ut 'FastConfig-0.9.3.zip'; Copy-Item -LiteralPath $zFix -Destination $mzs -Force
$mos = Join-Path $ut 'ms.json'; & (Join-Path $script:Root 'tools\Make-UpdateManifest.ps1') -Zip $mzs -ZipUrl 'https://example.invalid/FastConfig-0.9.3.zip' -Out $mos -Importance small | Out-Null
$mon = Join-Path $ut 'mn.json'; & (Join-Path $script:Root 'tools\Make-UpdateManifest.ps1') -Zip $mzs -ZipUrl 'https://example.invalid/FastConfig-0.9.3.zip' -Out $mon | Out-Null
Check 'make: -Importance small writes it, normal / default leaves the file at four fields' ((ConvertFrom-UpdateManifest (Get-Content -Raw $mos)).Importance -eq 'small' -and (@((Get-Content -Raw $mon | ConvertFrom-Json).PSObject.Properties.Name) -join ',') -eq 'version,zip,sha256,notes')

# ---- Make-UpdateManifest.ps1 ----
$mk = Join-Path $script:Root 'tools\Make-UpdateManifest.ps1'
$mz = Join-Path $ut 'FastConfig-0.9.1.zip'; Copy-Item -LiteralPath $zFix -Destination $mz -Force
$mo = Join-Path $ut 'm1.json'
& $mk -Zip $mz -ZipUrl 'https://example.invalid/FastConfig-0.9.1.zip' -Notes 'plain' -Out $mo | Out-Null
$mj = Get-Content -Raw $mo | ConvertFrom-Json
Check 'make: no flags = the old four fields only (no flagged / releases keys)' (@($mj.PSObject.Properties.Name) -join ',' -eq 'version,zip,sha256,notes' -and $mj.version -eq '0.9.1' -and $mj.sha256 -eq (Get-Sha $mz))
$mo2 = Join-Path $ut 'm2.json'
& $mk -Zip $mz -ZipUrl 'https://example.invalid/FastConfig-0.9.1.zip' -Out $mo2 -Flag '0.9.0=No automatic updates|minor|0.9.1', 'v0.8.0=Freezes|security' | Out-Null
$m2 = ConvertFrom-UpdateManifest (Get-Content -Raw $mo2)
Check 'make: -Flag repeatable, grades and fixedIn written, app parses them (security -> extreme), sorted by version' ($m2 -and $m2.Flagged.Count -eq 2 -and $m2.Flagged[0].Version -eq '0.8.0' -and $m2.Flagged[0].Severity -eq 'extreme' -and $m2.Flagged[1].Severity -eq 'minor' -and $m2.Flagged[1].FixedIn -eq '0.9.1' -and $m2.Flagged[1].Reason -eq 'No automatic updates' -and $m2.Releases.Count -eq 0)
$thrown = $false; try { & $mk -Zip $mz -ZipUrl 'https://example.invalid/z.zip' -Out (Join-Path $ut 'm3.json') -Flag '0.9.0=x|terrible' | Out-Null } catch { $thrown = $true }
Check 'make: bad severity refused, no file written' ($thrown -and -not (Test-Path (Join-Path $ut 'm3.json')))
# next release keeps the old flags and lists the old version as a release
$mz2 = Join-Path $ut 'FastConfig-0.9.2.zip'; Copy-Item -LiteralPath $zNew -Destination $mz2 -Force
$mo4 = Join-Path $ut 'm4.json'
& $mk -Zip $mz2 -ZipUrl 'https://example.invalid/FastConfig-0.9.2.zip' -Out $mo4 -KeepFrom $mo2 -Flag '0.9.1=Crashes on start|major|0.9.2' | Out-Null
$m4 = ConvertFrom-UpdateManifest (Get-Content -Raw $mo4)
Check 'make: -KeepFrom keeps old flags, adds the new one, lists 0.9.1 and 0.9.2 as releases, app reads it' ($m4 -and $m4.Version -eq '0.9.2' -and $m4.Flagged.Count -eq 3 -and $m4.Releases.Count -eq 2 -and $m4.Releases[0].Version -eq '0.9.1' -and $m4.Releases[1].Version -eq '0.9.2' -and (Get-UpdatePlan $m4 '0.9.1').Choices[0].Version -eq '0.9.2')
$ff = Join-Path $ut 'flags.json'; [IO.File]::WriteAllText($ff, '[{"version":"0.9.0","reason":"From file","severity":"major","fixedIn":"0.9.1"}]')
$mo5 = Join-Path $ut 'm5.json'
& $mk -Zip $mz -ZipUrl 'https://example.invalid/FastConfig-0.9.1.zip' -Out $mo5 -FlaggedFile $ff | Out-Null
$m5 = ConvertFrom-UpdateManifest (Get-Content -Raw $mo5)
Check 'make: -FlaggedFile read' ($m5 -and $m5.Flagged.Count -eq 1 -and $m5.Flagged[0].Reason -eq 'From file' -and $m5.Flagged[0].Severity -eq 'major')

$script:Store = $realStoreUpd
$script:Store.settings.netChoice = $netWas; Sync-NetGate
