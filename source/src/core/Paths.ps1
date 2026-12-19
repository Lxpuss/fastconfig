# App paths and constants.
# $script:Root est defini par le point d'entree (TryhardSwitch.ps1) ou par les tests.

$script:DataRoot = if ($env:TRYHARD_DATA) { $env:TRYHARD_DATA } else { Join-Path $env:APPDATA 'TryhardSwitch' }
$script:BinRoot  = if ($env:TRYHARD_DATA) { Join-Path $env:TRYHARD_DATA 'bin' } else { Join-Path $env:LOCALAPPDATA 'TryhardSwitch\bin' }

$script:App = [pscustomobject]@{
    Name         = 'FastConfig'
    Version      = '0.9.4'        # build / installer version (tools\Build-Exe.ps1, Build-Installer.ps1 read it)
    VersionLabel = '0.9.4 beta' # i18n-ok: what the player sees (Settings, crash report): this build is a beta of V1
    Root         = $script:Root
    DataDir      = $script:DataRoot
    DataFile     = Join-Path $script:DataRoot 'data.json'
    LogFile      = Join-Path $script:DataRoot 'app.log'
    BinDir       = $script:BinRoot
    IniPath      = Join-Path $env:LOCALAPPDATA 'FortniteGame\Saved\Config\WindowsClient\GameUserSettings.ini'
    FortniteUri  = 'com.epicgames.launcher://apps/fn%3A4fe75bbc5a674f4f9b356b5c90567da5%3AFortnite?action=launch&silent=true'
    FortniteProc = 'FortniteClient-Win64-Shipping'
}

# Update check (src\app\Updater.ps1, docs\UPDATES.md): where latest.json lives.
# Where latest.json lives: the GitHub release assets of the public repo (docs\UPDATES.md). A normal (not pre-release) release
# must carry an asset named exactly latest.json. A URL containing OWNER/REPO (tests) means the feature is inactive and silent.
$script:UpdateManifestUrl = 'https://github.com/Lxpuss/fastconfig/releases/latest/download/latest.json'

# "Support FastConfig" (src\core\Support.ps1, src\app\Support.ps1, docs\SUPPORT.md): the page the Donate button opens.
# TODO(owner): put the real https link (Ko-fi page) here. While it is the KOFI_URL_TODO placeholder the whole feature stays
# inactive and invisible: no reminder, no Settings card, no badge.
$script:SUPPORT_URL = 'https://ko-fi.com/lupussse'

New-Item -ItemType Directory -Force -Path $script:App.DataDir | Out-Null

# V1 scope (docs\V1-PLAN.md): the one switch list. These features keep their code in src\v2 (app, core, ui), which the
# public exe / installer / zip leave out; they are hidden everywhere and never run. They come back only when src\v2 is
# there AND TRYHARD_V2=1 (tests that cover them, a later version). Their saved settings stay untouched but turn nothing on.
$script:V2Features = @('mic', 'extratools', 'controller', 'sticks', 'pccheck', 'netdiag')
$script:V2Dir = Join-Path (Split-Path -Parent $PSScriptRoot) 'v2'
$script:V2On = ($env:TRYHARD_V2 -eq '1') -and (Test-Path -LiteralPath $script:V2Dir)
function Test-V2Hidden([string]$Id) { (-not $script:V2On) -and ($script:V2Features -contains $Id) }
# The V2 source files of one folder ('app' | 'core'), only while V2 is on. Dot-source them with a foreach STATEMENT (a
# ForEach-Object block would load them into a child scope).
function Get-V2Files([string]$Kind) { if (-not $script:V2On) { return @() }; @(Get-ChildItem -LiteralPath (Join-Path $script:V2Dir $Kind) -Filter '*.ps1' -File -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { $_.FullName }) }

# Long work on the window thread lets the window paint ($script:UiPump is set by the window layer, src\app\Actions.ps1).
function Invoke-UiPump { if ($script:UiPump) { try { & $script:UiPump } catch { } } }

# Language layer (Tx, Txn, Format-*): loaded with the first core file so every app, test and helper process has it (src\core\I18n.ps1, I0).
# Tests and tools load this file without the entry script: no pre-parse, the path itself is dot-sourced (TryhardSwitch.ps1 Get-PreParsedScript).
if (-not (Test-Path Function:\Get-PreParsedScript)) { function Get-PreParsedScript([string]$Path) { $Path } }
if (-not (Test-Path Function:\Stop-PreParse)) { function Stop-PreParse { } }
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'I18n.ps1')) { . (Get-PreParsedScript (Join-Path $PSScriptRoot 'I18n.ps1')) }
