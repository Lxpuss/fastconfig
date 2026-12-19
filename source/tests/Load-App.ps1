# Shared by the tests: the list of source files to dot-source, derived from TryhardSwitch.ps1 itself (same files, same
# order), so a file added to or removed from the app never leaves a test list stale.
#   foreach ($p in (Get-AppLoadList $Root 'core')) { . $p }   # src\core (+ src\v2\core when TRYHARD_V2=1)
#   foreach ($p in (Get-AppLoadList $Root 'app')) { . $p }    # src\app  (+ src\v2\app  when TRYHARD_V2=1)
# Dot-source with a foreach STATEMENT (a ForEach-Object block would load into a child scope).
function Get-AppLoadList([string]$Root, [ValidateSet('core', 'app')][string]$Layer) {
    $tok = $null; $err = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $Root 'TryhardSwitch.ps1'), [ref]$tok, [ref]$err)
    $fes = @($ast.FindAll({ param($n) $n -is [Management.Automation.Language.ForEachStatementAst] }, $true) | Sort-Object { $_.Extent.StartOffset })
    $groups = @(); $v2Done = $false; $out = New-Object Collections.Generic.List[string]
    $v2On = ($env:TRYHARD_V2 -eq '1') -and (Test-Path -LiteralPath (Join-Path $Root 'src\v2'))
    foreach ($fe in $fes) {
        $names = @($fe.Condition.FindAll({ param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] }, $true) | ForEach-Object { $_.Value })
        $body = $fe.Body.Extent.Text
        if ($body -match ('src\\' + $Layer + '\\\$f\.ps1')) {
            foreach ($n in $names) { $p = Join-Path $Root "src\$Layer\$n.ps1"; if (Test-Path -LiteralPath $p) { $out.Add($p) } elseif ($body -notmatch 'Test-Path') { throw "TryhardSwitch.ps1 loads src\$Layer\$n.ps1 but it does not exist" } }
            if (-not $v2Done) {   # the V2 files come right after the first group, like TryhardSwitch.ps1 (Get-V2Files)
                $v2Done = $true
                if ($v2On) { foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $Root "src\v2\$Layer") -Filter '*.ps1' -File -ErrorAction SilentlyContinue | Sort-Object Name)) { $out.Add($f.FullName) } }
            }
        }
    }
    if ($out.Count -eq 0) { throw "No $Layer load list found in TryhardSwitch.ps1" }
    $out.ToArray()
}
