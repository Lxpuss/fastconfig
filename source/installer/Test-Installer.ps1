# Sandbox test of the installer: build -> install -> verify -> refuse while running -> upgrade -> uninstall -> verify clean.
# Everything is redirected with /testroot (folder in %TEMP%, registry HKCU\Software\FastConfigTest). Silent: no window,
# the app is never started (the uninstaller only records the reset command in test mode), no process is ever killed.
# Also checks that the real Start Menu / Desktop / Installed apps key / Run value / %APPDATA%\TryhardSwitch are untouched.
# Usage: powershell -ExecutionPolicy Bypass -File installer\Test-Installer.ps1 [-Keep]
param([switch]$Keep)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$sandbox = Join-Path ([IO.Path]::GetTempPath()) ("FastConfig-insttest-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$tr = Join-Path $sandbox 'root'
$out1 = Join-Path $sandbox 'out1'; $out2 = Join-Path $sandbox 'out2'
$log = Join-Path $sandbox 'installer.log'
$testReg = 'HKCU:\Software\FastConfigTest'
$script:fail = 0; $script:pass = 0
function Check([string]$name, [bool]$ok) {
    if ($ok) { $script:pass++; Write-Host "  ok   $name" } else { $script:fail++; Write-Host "  FAIL $name" -ForegroundColor Red }
}
function Get-LnkTarget([string]$p) { $sh = New-Object -ComObject WScript.Shell; $t = $sh.CreateShortcut($p).TargetPath; [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($sh); $t }
function Invoke-Exe([string]$exe, [string[]]$a) {
    $p = Start-Process -FilePath $exe -ArgumentList $a -PassThru -Wait -WindowStyle Hidden
    $p.ExitCode
}
# The uninstaller hands over to a temp copy and exits; the result is read from its log ("RESULT=<code>").
function Invoke-Uninstall([string[]]$a) {
    $ul = Join-Path $sandbox ("uninstall-" + [guid]::NewGuid().ToString('N').Substring(0, 6) + ".log")
    $c = Invoke-Exe (Join-Path $instDir 'uninstall.exe') (@('/silent', "`"/testroot:$tr`"", "`"/log:$ul`"") + $a)
    if ($c -ne 0) { return "stage1-$c" }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 60) {
        if (Test-Path $ul) { $m = [regex]::Match((Get-Content -Raw $ul), 'RESULT=(\d+)'); if ($m.Success) { Start-Sleep -Milliseconds 300; return [int]$m.Groups[1].Value } }
        Start-Sleep -Milliseconds 200
    }
    return 'timeout'
}
function Get-RealState {
    $up = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\FastConfig'
    $data = Join-Path $env:APPDATA 'TryhardSwitch'
    [ordered]@{
        UninstallKey = if (Test-Path $up) { (Get-ItemProperty $up | Out-String) } else { '<none>' }
        RunValue     = [string](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name TryhardSwitch -ErrorAction SilentlyContinue).TryhardSwitch
        StartMenu    = (Test-Path (Join-Path ([Environment]::GetFolderPath('Programs')) 'FastConfig'))
        Desktop      = (Test-Path (Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'FastConfig.lnk'))
        Programs     = (Test-Path (Join-Path $env:LOCALAPPDATA 'Programs\FastConfig'))
        Data         = if (Test-Path $data) { (Get-ChildItem $data -Recurse -Force | ForEach-Object { "$($_.FullName)|$($_.LastWriteTimeUtc.Ticks)" }) -join ';' } else { '<none>' }
    }
}

if (Test-Path $testReg) { Remove-Item $testReg -Recurse -Force }
New-Item -ItemType Directory -Force $tr | Out-Null
$before = Get-RealState
$mutex = $null
try {
    Write-Host "Sandbox: $sandbox"
    Write-Host 'Build'
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tools\Build-Installer.ps1') -OutDir $out1 -Version 1.0.0 | Out-Null
    Check 'build 1.0.0' ($LASTEXITCODE -eq 0 -and (Test-Path "$out1\FastConfig-Setup-1.0.0.exe"))
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tools\Build-Installer.ps1') -OutDir $out2 -Version 1.0.1 -NoPortable | Out-Null
    Check 'build 1.0.1' ($LASTEXITCODE -eq 0 -and (Test-Path "$out2\FastConfig-Setup-1.0.1.exe"))
    $ErrorActionPreference = 'Continue'
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tools\Build-Installer.ps1') -OutDir $out1 -Version 1.0.0 2>&1 | Out-Null
    $ErrorActionPreference = 'Stop'
    Check 'build refuses to overwrite an existing artifact' ($LASTEXITCODE -ne 0)
    $setup1 = "$out1\FastConfig-Setup-1.0.0.exe"; $setup2 = "$out2\FastConfig-Setup-1.0.1.exe"
    $line = (Get-Content "$setup1.sha256").Trim()
    Check 'sha256 file matches' ($line -eq ((Get-FileHash -Algorithm SHA256 $setup1).Hash.ToLowerInvariant() + ' *FastConfig-Setup-1.0.0.exe'))

    Write-Host 'Portable zip'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $z = [IO.Compression.ZipFile]::OpenRead("$out1\FastConfig-1.0.0-portable.zip")
    $names = @($z.Entries | ForEach-Object { $_.FullName.Replace('\', '/') }); $z.Dispose()
    Check 'zip has FastConfig/FastConfig.exe' ($names -contains 'FastConfig/FastConfig.exe')
    Check 'zip has TryhardSwitch.ps1, src, assets' (($names -contains 'FastConfig/TryhardSwitch.ps1') -and ($names -contains 'FastConfig/src/core/Paths.ps1') -and (@($names -like 'FastConfig/assets/fonts/*').Count -ge 1))
    Check 'zip has the translations (lang/fr/common.json)' ($names -contains 'FastConfig/lang/fr/common.json')
    Check 'zip has no uninstall.exe, no user data' (-not ($names -like '*uninstall.exe') -and -not ($names -like '*data.json'))

    Write-Host 'Install 1.0.0'
    $c = Invoke-Exe $setup1 @('/silent', '/desktop', "`"/testroot:$tr`"", "`"/log:$log`"")
    Check 'setup exit 0' ($c -eq 0)
    $instDir = Join-Path $tr 'Programs\FastConfig'
    foreach ($f in 'FastConfig.exe', 'FastConfig - Emergency reset.exe', 'FastConfig - Emergency reset.bat', 'uninstall.exe', 'TryhardSwitch.ps1', 'src\core\Paths.ps1', 'src\native\Loader.ps1', 'FastConfig.install') {
        Check "file $f" (Test-Path (Join-Path $instDir $f))
    }
    # V1 (docs\V1-PLAN.md): English only and no V2 features in the public build
    Check 'no lang folder, no src\v2 (V1 build)' (-not (Test-Path (Join-Path $instDir 'lang')) -and -not (Test-Path (Join-Path $instDir 'src\v2')))
    Check 'fonts installed' (@(Get-ChildItem (Join-Path $instDir 'assets\fonts') -Filter *.ttf).Count -ge 1)
    $sm = Join-Path $tr 'StartMenu\Programs\FastConfig'
    Check 'Start Menu shortcut -> FastConfig.exe' ((Get-LnkTarget "$sm\FastConfig.lnk") -eq (Join-Path $instDir 'FastConfig.exe'))
    Check 'Start Menu reset shortcut' ((Get-LnkTarget "$sm\FastConfig - Emergency reset.lnk") -eq (Join-Path $instDir 'FastConfig - Emergency reset.exe'))
    Check 'Desktop shortcut' ((Get-LnkTarget (Join-Path $tr 'Desktop\FastConfig.lnk')) -eq (Join-Path $instDir 'FastConfig.exe'))
    $k = "$testReg\Uninstall\FastConfig"
    $r = Get-ItemProperty $k -ErrorAction SilentlyContinue
    Check 'registry DisplayName' ($r.DisplayName -eq 'FastConfig')
    Check 'registry DisplayVersion 1.0.0' ($r.DisplayVersion -eq '1.0.0')
    Check 'registry Publisher' ($r.Publisher -eq 'FastConfig')
    Check 'registry InstallLocation' ($r.InstallLocation -eq $instDir)
    Check 'registry UninstallString' ($r.UninstallString -eq "`"$instDir\uninstall.exe`"")
    Check 'registry DisplayIcon' ($r.DisplayIcon -eq "$instDir\FastConfig.exe,0")
    $kk = Get-Item $k
    Check 'registry EstimatedSize DWORD > 0' ($kk.GetValueKind('EstimatedSize') -eq 'DWord' -and $r.EstimatedSize -gt 100)
    Check 'registry NoModify/NoRepair' ($r.NoModify -eq 1 -and $r.NoRepair -eq 1)

    Write-Host 'Bad locations'
    $busy = Join-Path $tr 'Busy'; New-Item -ItemType Directory -Force $busy | Out-Null; Set-Content "$busy\x.txt" 'x'
    Check 'non-empty folder refused (6)' ((Invoke-Exe $setup1 @('/silent', "`"/testroot:$tr`"", "`"/dir:$busy`"")) -eq 6)
    Check 'test root itself refused (6)' ((Invoke-Exe $setup1 @('/silent', "`"/testroot:$tr`"", "`"/dir:$tr`"")) -eq 6)
    Check 'non-empty folder untouched' ((Get-Content "$busy\x.txt") -eq 'x')

    # app-made state: user data, compiled cache, startup entry, a stray file in the install folder
    $data = Join-Path $tr 'AppData\TryhardSwitch'; New-Item -ItemType Directory -Force $data | Out-Null; Set-Content "$data\data.json" '{"presets":[]}'
    $bin = Join-Path $tr 'LocalAppData\TryhardSwitch\bin'; New-Item -ItemType Directory -Force $bin | Out-Null; Set-Content "$bin\cache.dll" 'x'
    New-Item -Force "$testReg\Run" | Out-Null
    Set-ItemProperty "$testReg\Run" -Name TryhardSwitch -Value "powershell.exe -NoProfile -File `"$instDir\TryhardSwitch.ps1`" -Minimized"
    Set-Content (Join-Path $instDir 'stray.tmp') 'x'

    Write-Host 'Refuse while running'
    $mutex = New-Object Threading.Mutex($true, 'Local\FastConfigTest.SingleInstance')
    Check 'upgrade refused while running (5)' ((Invoke-Exe $setup2 @('/silent', "`"/testroot:$tr`"")) -eq 5)
    Check 'version unchanged after refusal' ((Get-ItemProperty $k).DisplayVersion -eq '1.0.0')
    Check 'uninstall refused while running (5)' ((Invoke-Uninstall @()) -eq 5)
    Check 'files kept after refusal' (Test-Path "$instDir\TryhardSwitch.ps1")
    $mutex.ReleaseMutex(); $mutex.Dispose(); $mutex = $null

    Write-Host 'Upgrade to 1.0.1'
    Check 'setup 1.0.1 exit 0' ((Invoke-Exe $setup2 @('/silent', "`"/testroot:$tr`"", "`"/log:$log`"")) -eq 0)
    Check 'registry DisplayVersion 1.0.1' ((Get-ItemProperty $k).DisplayVersion -eq '1.0.1')
    Check 'marker version 1.0.1' ((Get-Content -Raw "$instDir\FastConfig.install") -match 'version=1\.0\.1')
    Check 'same folder' ((Get-ItemProperty $k).InstallLocation -eq $instDir)
    Check 'user data kept' (Test-Path "$data\data.json")
    Check 'desktop shortcut kept' (Test-Path (Join-Path $tr 'Desktop\FastConfig.lnk'))
    Check 'stray file replaced away' (-not (Test-Path (Join-Path $instDir 'stray.tmp')))
    Check 'exe version 1.0.1' ((Get-Item "$instDir\uninstall.exe").VersionInfo.FileVersion -eq '1.0.1.0')

    Write-Host 'Uninstall (keep data)'
    Check 'uninstall result 0' ((Invoke-Uninstall @()) -eq 0)
    Check 'install folder gone' (-not (Test-Path $instDir))
    Check 'Start Menu folder gone' (-not (Test-Path $sm))
    Check 'desktop shortcut gone' (-not (Test-Path (Join-Path $tr 'Desktop\FastConfig.lnk')))
    Check 'registry key gone' (-not (Test-Path $k))
    Check 'startup entry gone' ($null -eq (Get-ItemProperty "$testReg\Run" -Name TryhardSwitch -ErrorAction SilentlyContinue))
    Check 'compiled cache gone' (-not (Test-Path $bin))
    Check 'user data kept' (Test-Path "$data\data.json")
    $ri = Join-Path $tr 'reset-invoked.txt'
    Check 'emergency reset invoked before removal' ((Test-Path $ri) -and ((Get-Content -Raw $ri) -match 'TryhardSwitch\.ps1" -Reset'))
    Start-Sleep -Seconds 4
    Check 'temp uninstaller copy deleted' (@(Get-ChildItem (Join-Path $tr 'Temp') -Filter 'FastConfig-uninstall-*.exe' -ErrorAction SilentlyContinue).Count -eq 0)
    Check 'no setup staging left' (@(Get-ChildItem (Join-Path $tr 'Temp') -Directory -ErrorAction SilentlyContinue).Count -eq 0)

    Write-Host 'Reinstall + uninstall (remove data, foreign startup entry kept)'
    Remove-Item $ri -Force
    Check 'reinstall exit 0' ((Invoke-Exe $setup2 @('/silent', "`"/testroot:$tr`"")) -eq 0)
    Check 'no desktop shortcut without /desktop' (-not (Test-Path (Join-Path $tr 'Desktop\FastConfig.lnk')))
    Set-ItemProperty "$testReg\Run" -Name TryhardSwitch -Value 'powershell.exe -File "D:\Elsewhere\TryhardSwitch.ps1"'
    Check 'uninstall /removedata result 0' ((Invoke-Uninstall @('/removedata')) -eq 0)
    Check 'user data removed' (-not (Test-Path $data))
    Check 'foreign startup entry kept' ((Get-ItemProperty "$testReg\Run" -Name TryhardSwitch -ErrorAction SilentlyContinue).TryhardSwitch -like '*Elsewhere*')
    Check 'install folder gone' (-not (Test-Path $instDir))
    Check 'registry key gone' (-not (Test-Path $k))
} finally {
    if ($mutex) { try { $mutex.ReleaseMutex() } catch { }; $mutex.Dispose() }
    $after = Get-RealState
    foreach ($n in $before.Keys) {
        if ($n -eq 'Data' -and $before[$n] -ne $after[$n]) {
            # The installer never writes there; a running FastConfig (or another test run) may update data.json / app.log meanwhile.
            $d = Compare-Object @($before[$n] -split ';') @($after[$n] -split ';') | ForEach-Object { ($_.InputObject -split '\|')[0] } | Sort-Object -Unique
            $other = @($d | Where-Object { $_ -notmatch '\\(data\.json|app\.log|running\.lock|fps\.txt|[^\\]+\.tmp)$' })
            Check "real system untouched: Data (only app-written files changed: $((@($d) | Split-Path -Leaf) -join ', '))" ($other.Count -eq 0)
        } else { Check "real system untouched: $n" ($before[$n] -eq $after[$n]) }
    }
    if (-not $Keep) {
        Start-Sleep -Milliseconds 500
        Remove-Item $testReg -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item $sandbox -Recurse -Force -ErrorAction SilentlyContinue
    } else { Write-Host "Kept: $sandbox and $testReg" }
}
Write-Host ("{0} passed, {1} failed" -f $script:pass, $script:fail)
if ($script:fail) { exit 1 }
