# NVIDIA Digital Vibrance (src\core\ScreenMode.ps1) with a fake driver, plus the real src\native\Vibrance.cs behind its test
# lock (read only: nothing is ever written to the driver). Own process. Never sets TRYHARD_REAL_DISPLAY.
# Prints "vibrance tests: N passed, M failed"; exit code = failures.
$ErrorActionPreference = 'Stop'
$script:Root = Split-Path $PSScriptRoot -Parent
$env:TRYHARD_DATA = Join-Path ([IO.Path]::GetTempPath()) ('tryhard-vib-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$env:TRYHARD_LANG = 'en'
Remove-Item Env:\TRYHARD_REAL_DISPLAY -ErrorAction SilentlyContinue
foreach ($f in 'Paths', 'Logger', 'Profile', 'Overlays', 'Storage', 'NetChoice', 'IniFile', 'FortniteRestore', 'ScreenMode', 'TryhardService', 'CrossLib', 'Share') { . (Join-Path $script:Root "src\core\$f.ps1") }
New-Item -ItemType Directory -Force $script:App.DataDir | Out-Null
$script:Store = New-DefaultStore
$pass = 0; $fail = 0
function Check([string]$Name, $Ok) { if ($Ok) { $script:pass++; Write-Host "  ok   $Name" } else { $script:fail++; Write-Host "  FAIL $Name" } }

# fake driver + fake screen
$script:Vib = @{ '' = 10; '\\.\DISPLAY2' = 0 }; $script:VibPct = @{ '' = 58; '\\.\DISPLAY2' = 50 }; $script:Writes = 0; $script:Refuse = $false
$script:VibranceIO = @{
    Info       = { param($Dev) if ($script:Vib.ContainsKey($Dev)) { $script:Vib[$Dev]; 0; 63 } }
    Set        = { param($Dev, $Level) if ($script:Refuse) { return $false }; $script:Writes++; $script:Vib[$Dev] = $Level; $true }
    Percent    = { param($Dev) $script:VibPct[$Dev] }
    SetPercent = { param($Dev, $Pct) $script:Writes++; $script:Vib[$Dev] = "pct$Pct"; $true }
}
$script:DisplayIO = @{
    Monitors = { [pscustomobject]@{ Name = '\\.\DISPLAY1'; Primary = $true; Label = 'a' }; [pscustomobject]@{ Name = '\\.\DISPLAY2'; Primary = $false; Label = 'b' } }
    Modes = { param($Dev) }; Current = { param($Dev) 1920; 1080; 144 }; Native = { param($Dev) 1920; 1080; 144 }
    Set = { param($Dev, $W, $H, $Hz, $Fo) 0 }; Restore = { param($Dev) 0 }
    Gamma = { param($Dev, $Bri, $Con, $Gam) $true }; GammaDistance = { param($Dev) 0 }
}
$file = Join-Path $script:App.DataDir 'vibrance-original.json'

Check 'preset value: 0 / absent / under 50 = leave it, capped at 100' ((New-Profile -Name a).vib -eq 0 -and (New-Profile -Name a -Vib 30).vib -eq 0 -and (New-Profile -Name a -Vib 400).vib -eq 100 -and (ConvertTo-Profile ([pscustomobject]@{ name = 'a' })).vib -eq 0)
Check 'preset value survives a copy and a share code' ((ConvertTo-Profile (New-Profile -Name a -Vib 80)).vib -eq 80 -and (ConvertFrom-ShareProfile (Read-ShareCode (New-ShareProfileCode (New-Profile -Name a -Vib 80))).Data).vib -eq 80)
Check 'percent -> level' ((ConvertTo-VibranceLevel 50 0 63) -eq 0 -and (ConvertTo-VibranceLevel 100 0 63) -eq 63 -and (ConvertTo-VibranceLevel 80 0 63) -eq 38)

$r = Invoke-ScreenActivate (New-Profile -Name n) $true
Check 'preset without vibrance: nothing written, nothing saved' ($r.Ok -and $script:Writes -eq 0 -and -not (Test-Path $file))
$r = Invoke-ScreenActivate (New-Profile -Name v -Vib 80) $true
Check 'activate: level written, original saved' ($r.Ok -and $script:Vib[''] -eq 38 -and (Read-OriginalVibrance)[''].level -eq 10 -and (Test-VibranceApplied))
[void](Invoke-ScreenActivate (New-Profile -Name v2 -Vib 100) $true)
Check 'second preset: original never overwritten' ($script:Vib[''] -eq 63 -and (Read-OriginalVibrance)[''].level -eq 10)
[void](Invoke-ScreenActivate (New-Profile -Name n) $true)
Check 'switch to a preset without vibrance: put back' ($script:Vib[''] -eq 10 -and -not (Test-Path $file))
[void](Invoke-ScreenActivate (New-Profile -Name v -Vib 80) $true)
Reset-Screen
Check 'back to normal: exact level back, file gone' ($script:Vib[''] -eq 10 -and -not (Test-Path $file))
[void](Invoke-ScreenActivate (New-Profile -Name off -Vib 80 -MStretch $true -MColors $false) $true)
Check 'colours part off: vibrance untouched' ($script:Vib[''] -eq 10 -and -not (Test-Path $file))

# crash: only the file is left
[void](Invoke-ScreenActivate (New-Profile -Name v -Vib 80) $true)
Check 'on with vibrance only: state kept at the next start' (-not (Repair-ActiveState (New-Profile -Name v -Vib 80)) -and $script:Store.state.active)
Reset-Screen
Check 'after a restart: restored from the file' ($script:Vib[''] -eq 10)

# monitor of the preset, and moving to another one
[void](Invoke-ScreenActivate (New-Profile -Name m -Vib 90 -Mon '\\.\DISPLAY2') $true)
Check 'second monitor: only that one' ($script:Vib['\\.\DISPLAY2'] -eq 50 -and $script:Vib[''] -eq 10)
[void](Invoke-ScreenActivate (New-Profile -Name v -Vib 80) $true)
Check 'preset moved to the main monitor: the other one back' ($script:Vib['\\.\DISPLAY2'] -eq 0 -and $script:Vib[''] -eq 38)
Reset-Screen

# failures
$script:Refuse = $true
$r = Invoke-ScreenActivate (New-Profile -Name v -Vib 80) $true
Check 'driver refuses: said, nothing else broken' (-not $r.Ok -and ($r.Messages -join ' ') -match 'vibrance' -and $script:Store.state.active)
$script:Refuse = $false; Reset-Screen
$script:VibPct[''] = 30; $script:Vib[''] = 0
[void](Set-Vibrance 80 ''); Reset-Screen
Check 'original under 50 %: put back as a percentage' ($script:Vib[''] -eq 'pct30')
$script:Vib = @{}; $w = $script:Writes
$r = Invoke-ScreenActivate (New-Profile -Name v -Vib 80) $true
Check 'no NVIDIA: ignored without an error' ($r.Ok -and $script:Writes -eq $w -and -not (Test-VibranceSupported '') -and -not (Test-Path $file))
[IO.File]::WriteAllText($file, '{ broken')
$script:Vib = @{ '' = 5 }
Check 'unreadable file: nothing changed, not overwritten' (-not (Set-Vibrance 80 '') -and (Set-Vibrance 0 '') -and $script:Vib[''] -eq 5 -and [IO.File]::ReadAllText($file) -eq '{ broken')
Remove-Item -LiteralPath $file -Force

# the real class: compiles with warnings as errors, locked, reading only
Add-Type -Path (Join-Path $script:Root 'src\native\Vibrance.cs') -ReferencedAssemblies 'System.Windows.Forms'
$locked = [bool][Vibrance].GetField('Locked', [Reflection.BindingFlags]'NonPublic,Static').GetValue($null)
Check 'lock on when TRYHARD_DATA is set' $locked
if ($locked) {
    Check 'unknown monitor: not supported, no exception' ($null -eq [Vibrance]::Info('\\.\DISPLAY99') -and -not [Vibrance]::Set('\\.\DISPLAY99', 5) -and [Vibrance]::Percent('\\.\DISPLAY99') -eq -1)
    $src = [IO.File]::ReadAllText((Join-Path $script:Root 'src\native\Vibrance.cs'))
    $raw = @($src -split "`n" | Where-Object { $_ -match 'return setE?x?\w*\(h,' }).Count
    $guards = @([regex]::Matches($src, 'if \(Locked\) \{')).Count
    Check 'both driver writes sit behind the lock' ($raw -eq 2 -and $guards -eq 2)
    $i = [Vibrance]::Info('')
    if ($i) {
        Write-Host "       (this PC: level $($i[0]) of $($i[1])..$($i[2]), panel $([Vibrance]::Percent(''))%)"
        Check 'locked write kept in memory only' ([Vibrance]::Set('', 20) -and [Vibrance]::Info('')[0] -eq 20 -and [Vibrance]::Percent('') -eq [Vibrance]::Percent(''))
    }
}
Remove-Item -LiteralPath $env:TRYHARD_DATA -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "vibrance tests: $pass passed, $fail failed"
exit $fail