# Sensitivity converter (WP8): src\core\Sensitivity.ps1. Pure maths, no window, no file, no setting.
# Dot-sourced by Run-Tests.ps1 (uses its Check) and runnable alone with a Check function defined.
Write-Host 'Sensitivity converter: known conversions, round trips, bad input' -ForegroundColor Cyan
. (Join-Path $script:Root 'src\core\Sensitivity.ps1')
$near = { param($a, $b, $tol) [Math]::Abs([double]$a - [double]$b) -le $tol }

$ids = @(Get-SensGames | ForEach-Object { $_.Id })
Check "sensitivity: the games are Fortnite, CS2, Valorant, Apex, Overwatch 2, R6 and a custom yaw ($($ids -join ','))" (($ids -join ',') -eq 'fortnite,cs2,valorant,apex,ow2,r6,custom' -and (Get-SensGame 'cs2').Name -eq 'Counter-Strike 2')

# the acceptance case of the plan: Valorant 0.4 @ 800 -> CS2 1.273 @ 800 (tolerance 0.005)
$r = Convert-Sensitivity 'valorant' '0.4' '800' 'cs2' '800'
Check "sensitivity: Valorant 0.4 @800 -> CS2 1.273 @800 ($($r.Text))" ($r.Ok -and (& $near $r.Sens 1.273 0.005) -and $r.Text -eq '1.273')
$r = Convert-Sensitivity 'cs2' '1.273' '800' 'valorant' '800'
Check "sensitivity: CS2 1.273 @800 -> Valorant 0.4 ($($r.Text))" ($r.Ok -and (& $near $r.Sens 0.4 0.001))
$r = Convert-Sensitivity 'cs2' '1' '800' 'ow2' '800'
Check "sensitivity: CS2 1 -> Overwatch 2 3.333 (OW2 yaw is 0.0066) ($($r.Text))" ($r.Ok -and (& $near $r.Sens 3.3333 0.001))
$r = Convert-Sensitivity 'cs2' '1.5' '800' 'apex' '800'
Check 'sensitivity: Apex uses the Source yaw, so CS2 1.5 = Apex 1.5' ($r.Ok -and (& $near $r.Sens 1.5 1e-9))
$r = Convert-Sensitivity 'fortnite' '8' '800' 'cs2' '800'
Check "sensitivity: Fortnite 8% @800 -> CS2 2.02 ($($r.Text))" ($r.Ok -and (& $near $r.Sens (8 * 0.005555 / 0.022) 1e-9) -and (& $near $r.Sens 2.02 0.005))
$r = Convert-Sensitivity 'cs2' '1' '800' 'r6' '800'
Check "sensitivity: CS2 1 -> Rainbow Six 3.84 (yaw 0.00573) ($($r.Text))" ($r.Ok -and (& $near $r.Sens (0.022 / 0.00573) 1e-9))

# DPI: halve the DPI, double the sensitivity; same game, same feel
$r = Convert-Sensitivity 'cs2' '1' '800' 'cs2' '1600'
Check 'sensitivity: same game, DPI 800 -> 1600 halves the sensitivity' ($r.Ok -and (& $near $r.Sens 0.5 1e-9))
$r = Convert-Sensitivity 'valorant' '0.4' '1600' 'valorant' '400'
Check 'sensitivity: DPI 1600 -> 400 multiplies it by 4' ($r.Ok -and (& $near $r.Sens 1.6 1e-9))

# cm per 360
$r = Convert-Sensitivity 'cs2' '1' '800' 'valorant' '800'
Check "sensitivity: CS2 1 @800 DPI = 51.9 cm per 360 ($(Format-SensDistance $r.Cm360) cm, $(Format-SensDistance $r.In360) in)" ((& $near $r.Cm360 51.95 0.05) -and (& $near $r.In360 ($r.Cm360 / 2.54) 1e-9))
$a = (Convert-Sensitivity 'valorant' '0.4' '800' 'cs2' '800').Cm360
Check "sensitivity: Valorant 0.4 @800 = 40.8 cm per 360 ($(Format-SensDistance $a))" (& $near $a 40.82 0.05)
$x = Get-SensCm360 0.022 1.273 800; $y = Get-SensCm360 0.07 0.4 800
Check 'sensitivity: both sides of a conversion turn the same per cm (cm per 360 equal)' (& $near $x $y 0.05)

# round trip through every pair and a few DPI changes: back to the start
$bad = @()
foreach ($f in 'fortnite', 'cs2', 'valorant', 'apex', 'ow2', 'r6') { foreach ($t in 'fortnite', 'cs2', 'valorant', 'apex', 'ow2', 'r6') {
    foreach ($d in @(@(400, 800), @(800, 800), @(1600, 3200))) {
        $go = Convert-Sensitivity $f '2.5' $d[0] $t $d[1]
        $back = Convert-Sensitivity $t $go.Sens $d[1] $f $d[0]
        if (-not $go.Ok -or -not $back.Ok -or -not (& $near $back.Sens 2.5 1e-9)) { $bad += "$f>$t@$($d -join '/')" }
    } } }
Check "sensitivity: round trip over all 36 pairs x 3 DPI pairs gives the start value back ($($bad -join ' '))" ($bad.Count -eq 0)

# custom yaw: equals the game it copies; needs a value
$r = Convert-Sensitivity 'custom' '1.273' '800' 'valorant' '800' '0.022'
Check "sensitivity: custom yaw 0.022 behaves like CS2 ($($r.Text))" ($r.Ok -and (& $near $r.Sens 0.4 0.001))
$r = Convert-Sensitivity 'valorant' '0.4' '800' 'custom' '800' '0,022'
Check "sensitivity: custom yaw accepts a decimal comma ($($r.Text))" ($r.Ok -and $r.Text -eq '1.273')
Check 'sensitivity: custom yaw missing, zero, negative, text or absurd is refused with a message' ((@('', '0', '-1', 'x', '999') | Where-Object { $rr = Convert-Sensitivity 'custom' '1' '800' 'cs2' '800' $_; $rr.Ok -or -not $rr.Message }).Count -eq 0)

# bad input never throws and never gives a number
$cases = @(
    @('cs2', '', '800', 'valorant', '800'), @('cs2', '0', '800', 'valorant', '800'), @('cs2', '-1', '800', 'valorant', '800'),
    @('cs2', 'abc', '800', 'valorant', '800'), @('cs2', '1e5', '800', 'valorant', '800'), @('cs2', '1', '', 'valorant', '800'),
    @('cs2', '1', '800', 'valorant', '0'), @('cs2', '1', '999999999', 'valorant', '800'), @('nope', '1', '800', 'valorant', '800'),
    @('cs2', '1', '800', 'nope', '800'), @('cs2', '1.2.3', '800', 'valorant', '800'), @('cs2', '99999999999999', '800', 'valorant', '800')
)
$leak = @(); $threw = 0
foreach ($c in $cases) { try { $rr = Convert-Sensitivity $c[0] $c[1] $c[2] $c[3] $c[4]; if ($rr.Ok -or -not $rr.Message) { $leak += ($c -join '|') } } catch { $threw++ } }
Check "sensitivity: 12 bad inputs (empty, 0, negative, text, exponent, huge, unknown game) are refused, none throws ($($leak -join ' ; '))" ($leak.Count -eq 0 -and $threw -eq 0)
$r = Convert-Sensitivity 'cs2' ' 1,27 ' ' 800 ' 'valorant' '800'
Check 'sensitivity: spaces and a decimal comma are accepted' ($r.Ok -and (& $near $r.Sens (1.27 * 0.022 / 0.07) 1e-9))
Check 'sensitivity: ConvertTo-SensNumber is strict (Infinity, NaN, hex, signs refused)' (($null -eq (ConvertTo-SensNumber 'Infinity')) -and ($null -eq (ConvertTo-SensNumber 'NaN')) -and ($null -eq (ConvertTo-SensNumber '0x10')) -and ($null -eq (ConvertTo-SensNumber '+3')) -and ($null -eq (ConvertTo-SensNumber $null)) -and (ConvertTo-SensNumber '.5') -eq 0.5)

# text
Check 'sensitivity: values are shown with 3 decimals, trailing zeros removed (1.273, 0.4, 12.5, 3)' ((Format-SensValue 1.27272727) -eq '1.273' -and (Format-SensValue 0.4) -eq '0.4' -and (Format-SensValue 12.5) -eq '12.5' -and (Format-SensValue 3.0) -eq '3')
Check 'sensitivity: tiny values keep 4 decimals, never show as 0' ((Format-SensValue 0.01234567) -eq '0.0123' -and (Format-SensValue 0.00001) -ne '0')
$sm = Get-SensSummary 'valorant' '0.4' '800' 'cs2' '800'
Check "sensitivity: the copied line names both games, both values and the cm per 360 ($sm)" ($sm -eq 'Valorant 0.4 @ 800 DPI = Counter-Strike 2 1.273 @ 800 DPI (40.8 cm per 360)' -and (Get-SensSummary 'valorant' '' '800' 'cs2' '800') -eq '')

# invariant culture: a French / German machine must not change the numbers
$old = [Threading.Thread]::CurrentThread.CurrentCulture
try {
    [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('fr-FR')
    $r = Convert-Sensitivity 'valorant' '0.4' '800' 'cs2' '800'
    Check "sensitivity: same result on a French culture ($($r.Text))" ($r.Ok -and $r.Text -eq '1.273' -and (Get-SensSummary 'valorant' '0,4' '800' 'cs2' '800') -match '1\.273')
} finally { [Threading.Thread]::CurrentThread.CurrentCulture = $old }

# the converter writes nothing: no file, no store, no clipboard in the maths; the page never saves
$src = [IO.File]::ReadAllText((Join-Path $script:Root 'src\core\Sensitivity.ps1'))
$pgSrc = [IO.File]::ReadAllText((Join-Path $script:Root 'src\app\SensitivityPage.ps1'))
Check 'sensitivity: no file, store or process call in the converter (core + page)' (($src + $pgSrc) -notmatch 'Set-Content|Out-File|Add-Content|WriteAllText|Save-Store|Set-StoreSetting|New-Item|Remove-Item|Start-Process|Invoke-WebRequest')
Check 'sensitivity: the page handlers are not closures (no GetNewClosure) and the Stick calibration page has none either' (($pgSrc -notmatch 'GetNewClosure') -and ([IO.File]::ReadAllText((Join-Path $script:Root 'src\v2\app\SticksPage.ps1')) -notmatch '\)\.GetNewClosure\(\)'))
Check 'sensitivity: no "Coming soon" text left in the Tools pages' ((@('ControllerPage', 'SticksPage', 'ExtraToolsPage', 'NetDiagPage', 'SharePage', 'SensitivityPage') | Where-Object { [IO.File]::ReadAllText($(if (Test-Path (Join-Path $script:Root "src\app\$_.ps1")) { Join-Path $script:Root "src\app\$_.ps1" } else { Join-Path $script:Root "src\v2\app\$_.ps1" })) -match 'Coming soon' }).Count -eq 0)
