# Checks and tidies French fragments (lang\fr\*.json, docs\I18N-WORKERS.md): parses each file, applies the French
# typography of docs\I18N-PLAN.md 1.6 to the VALUES (keys = English, untouched), rewrites the file one entry per line,
# UTF-8 with BOM (Windows PowerShell 5.1 reads the accents right). Same entries, same order. Idempotent.
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\i18n-fix.ps1 lang\fr\home.json [more files]
#   ... -Check        report only (exit 1 when a file would change or does not parse)
# Rules: "..." -> U+2026; ' -> U+2019; "x" -> U+00AB U+202F x U+202F U+00BB; U+00A0 before ':'; U+202F before ; ! ? and
# %; U+00A0 between a number (or {0}) and a unit (s, ms, Hz, Go, Mo, Ko, px, fps, dpi, min, h). Placeholders {0:0.0}
# and times (12:30) are left alone.
param([Parameter(Position = 0, ValueFromRemainingArguments = $true)][string[]]$Path, [switch]$Check)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if (-not ('L' -as [type])) { Add-Type -LiteralPath (Join-Path $root 'src\ui\I18n.cs') }

$NB = [string][char]0x00A0; $NN = [string][char]0x202F
$LQ = [string][char]0x00AB; $RQ = [string][char]0x00BB; $AP = [string][char]0x2019; $EL = [string][char]0x2026

function Format-FrTypography([string]$v) {
    # protect placeholders: {0}, {1:0.0}
    $ph = New-Object Collections.Generic.List[string]
    $s = [regex]::Replace($v, '\{\d+(,[-\d]+)?(:[^}]*)?\}', { param($m) $ph.Add($m.Value); [string][char]0xE000 + [char](0xE100 + $ph.Count - 1) })
    $s = $s.Replace('...', $EL)
    $s = [regex]::Replace($s, '"([^"]*)"', { param($m) $LQ + $NN + $m.Groups[1].Value.Trim() + $NN + $RQ })
    $s = $s.Replace("'", $AP)
    $s = [regex]::Replace($s, ($LQ + '[ ' + $NB + $NN + ']?'), ($LQ + $NN))
    $s = [regex]::Replace($s, ('[ ' + $NB + $NN + ']?' + $RQ), ($NN + $RQ))
    $s = [regex]::Replace($s, ('(?<=[^\s\d' + $NB + $NN + '])[ ' + $NN + ']?:(?=\s|$)'), ($NB + ':'))
    $s = [regex]::Replace($s, ('(?<=[^\s' + $NB + $NN + '])[ ' + $NB + ']?([;!?])(?=\s|$|' + $RQ + ')'), { param($m) $NN + $m.Groups[1].Value })
    $s = [regex]::Replace($s, ('(\d|' + [char]0xE000 + '.)[ ' + $NB + ']?%'), { param($m) $m.Groups[1].Value + $NN + '%' })
    $s = [regex]::Replace($s, ('(\d|' + [char]0xE000 + '.) (ms|s|min|h|Hz|Go|Mo|Ko|px|fps|FPS|dpi|DPI)\b'), { param($m) $m.Groups[1].Value + $NB + $m.Groups[2].Value })
    # placeholders back
    $s = [regex]::Replace($s, ([string][char]0xE000 + '(.)'), { param($m) $ph[[int][char]$m.Groups[1].Value - 0xE100] })
    return $s
}
function ConvertTo-JsonString([string]$s) {
    $b = New-Object Text.StringBuilder
    [void]$b.Append('"')
    foreach ($c in $s.ToCharArray()) {
        switch ([int]$c) {
            34 { [void]$b.Append('\"') } 92 { [void]$b.Append('\\') } 10 { [void]$b.Append('\n') } 13 { [void]$b.Append('\r') } 9 { [void]$b.Append('\t') }
            default { if ([int]$c -lt 32) { [void]$b.Append(('\u{0:x4}' -f [int]$c)) } else { [void]$b.Append($c) } }
        }
    }
    [void]$b.Append('"')
    return $b.ToString()
}
# Ordered entries of a fragment (the C# reader keeps no order: keys are read back in file order here).
function Read-FragmentOrdered([string]$File) {
    $text = [IO.File]::ReadAllText($File, [Text.Encoding]::UTF8)
    $err = $null; $d = [L]::ParseFlat($text, [ref]$err)
    if ($null -eq $d) { throw "$File : $err" }
    $keys = New-Object Collections.Generic.List[string]
    foreach ($m in [regex]::Matches($text, '(?m)^\s*"((?:[^"\\]|\\.)*)"\s*:')) {
        $e = $null; $one = [L]::ParseFlat('{"' + $m.Groups[1].Value + '":""}', [ref]$e)
        if ($one) { foreach ($k in $one.Keys) { if ($d.ContainsKey($k) -and -not $keys.Contains($k)) { $keys.Add($k) } } }
    }
    foreach ($k in $d.Keys) { if (-not $keys.Contains($k)) { $keys.Add($k) } }   # entries not one per line
    $o = [ordered]@{}; foreach ($k in $keys) { $o[$k] = $d[$k] }
    return $o
}
function Write-Fragment([string]$File, $Entries) {
    $lines = New-Object Collections.Generic.List[string]
    $lines.Add('{')
    $i = 0; $n = $Entries.Count
    foreach ($k in $Entries.Keys) { $i++; $lines.Add('  ' + (ConvertTo-JsonString $k) + ': ' + (ConvertTo-JsonString ([string]$Entries[$k])) + $(if ($i -lt $n) { ',' } else { '' })) }
    $lines.Add('}')
    [IO.File]::WriteAllText($File, (($lines -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $true))
}

if ($MyInvocation.InvocationName -ne '.') {
    $bad = 0
    foreach ($p in @($Path)) {
        $f = if ([IO.Path]::IsPathRooted($p)) { $p } else { Join-Path (Get-Location) $p }
        try { $e = Read-FragmentOrdered $f } catch { Write-Host "FAIL $p : $($_.Exception.Message)"; $bad++; continue }
        $new = [ordered]@{}; $changed = 0
        foreach ($k in $e.Keys) { $v = Format-FrTypography ([string]$e[$k]); if ($v -cne [string]$e[$k]) { $changed++ }; $new[$k] = $v }
        if ($Check) { if ($changed) { Write-Host "$p : $changed value(s) would change"; $bad++ } else { Write-Host "$p : ok ($($e.Count) entries)" }; continue }
        Write-Fragment $f $new
        Write-Host "$p : $($e.Count) entries, $changed value(s) tidied"
    }
    exit $(if ($bad) { 1 } else { 0 })
}
