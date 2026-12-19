# What the app calls that the Fortnite plugin provides: without the plugin each call does nothing. The plugin's files are
# dot-sourced right after this one and replace these. Everything that UNDOES a change to Fortnite's file is not here: it
# stays in the app (src\core\FortniteRestore.ps1, src\core\TryhardService.ps1).
function Start-FortniteGame { return $false }
function Test-EpicInstalled { return $false }
function Sync-FortniteStretch($Profile) { return [pscustomobject]@{ Message = ''; Hint = '' } }
function Save-StretchOriginal([string]$Res, [string]$Device = '') { }
function Get-ProfileGfxChanges($Profile) { return @() }
function Get-PendingStretchText { return '' }
function Get-GameWindowKind { return 'unknown' }
function Get-IniWindowMode { return '' }
function Get-ExclusiveNotice($Profile) { return '' }
function Get-WModeWarning($P, [switch]$Applied) { return '' }
function Invoke-PendingApply { return $null }
function Invoke-PendingGfxFile { return $null }
function Sync-RendererChoice([switch]$Now) { return 'off' }
function Get-RendererChoice { return '' }
function Get-Accounts { return @() }
function Get-CrossPadFromFortnite($R) { return $null }
