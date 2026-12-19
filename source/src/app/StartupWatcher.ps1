# Tiny hidden watcher for Settings > Start with Windows > "When a game starts" (settings.startMode = game). It starts FastConfig when one of your games starts and
# keeps watching (2 s process cache) so it also works for a later session of the game. It loads nothing else: no UI, no native code.
param([string]$Root = '', [switch]$Minimized)
$ErrorActionPreference = 'SilentlyContinue'
if (-not $Root) { $Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent }
. (Join-Path $Root 'src\core\Startup.ps1')
$first = $false; $one = New-Object Threading.Mutex($true, 'Local\TryhardSwitch.StartupWatcher', [ref]$first)
if (-not $first) { return }   # already watching
$names = Get-StartupGameExes; $lastRead = Get-Date; $handled = $false
$app = Join-Path $Root 'TryhardSwitch.ps1'
$env:FASTCONFIG_FROM_GAME = '1'   # the app it starts: the running game is the start that opened it (Actions.ps1, $script:StartedForGame)
while ($true) {
    Start-Sleep -Seconds 2
    if (((Get-Date) - $lastRead).TotalSeconds -gt 60) { $names = Get-StartupGameExes; $lastRead = Get-Date }
    $running = Test-StartupGameRunning $names
    $m = $null; $appRunning = [Threading.Mutex]::TryOpenExisting("Local\TryhardSwitch.SingleInstance$(if ($env:TRYHARD_DATA) { '.test.' + ($env:TRYHARD_DATA.ToLowerInvariant().GetHashCode() -band 0x7fffffff) })", [ref]$m); if ($m) { $m.Dispose() }   # i18n-ok
    $d = Step-StartupWatch $running $appRunning $handled; $handled = $d.Handled
    if ($d.Launch -and (Test-Path -LiteralPath $app)) {
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', ('"{0}"' -f $app))   # Start-Process does not quote: a user name with a space
        if ($Minimized) { $a += '-Minimized' }
        Start-Process powershell.exe -ArgumentList $a -WindowStyle Hidden
    }
}
