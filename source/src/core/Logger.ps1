# App log (text file, rotates at 512 KB).
# Sert uniquement au diagnostic : aucune donnee personnelle n'y est ecrite.

function Write-Log {
    param(
        [ValidateSet('INFO', 'WARN', 'ERROR')][string]$Level = 'INFO',
        [Parameter(Mandatory)][string]$Message
    )
    try {
        $f = $script:App.LogFile
        # .NET calls instead of Test-Path / Get-Item / Add-Content (about 3 ms each, a dozen lines per Activate); same file,
        # same text, UTF-8 with a BOM only on a new file, opened shared like Add-Content (the hidden helpers log too)
        if ([IO.File]::Exists($f) -and ((New-Object IO.FileInfo $f).Length -gt 524288)) { Move-Item -LiteralPath $f -Destination "$f.old" -Force }
        $line = '{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), $Level, $Message
        $fs = New-Object IO.FileStream($f, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
        try { $w = New-Object IO.StreamWriter($fs, (New-Object Text.UTF8Encoding $true)); $w.Write($line + "`r`n"); $w.Flush() } finally { $fs.Dispose() }
    } catch { }
}
