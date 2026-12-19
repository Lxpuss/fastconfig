# The only plugins this copy of FastConfig accepts: id, version, the pinned release asset and its SHA-256.
# tools\Build-Exe.ps1 writes Sha256 into the BUILT copy of this file. Empty here (source tree): nothing can be installed.
# Nothing outside this file can add a plugin or change an address: there is no remote list.
$script:PluginCatalog = @(
    @{
        Id      = 'fortnite'
        Version = '0.9.4'
        Name    = 'Fortnite'
        Text    = 'Fortnite graphics with each preset, rendering mode, Epic Games launch and account switcher, key presets, your Fortnite keys in the crosshair and overlays.'   # i18n-ok (both languages here)
        NameFr  = 'Fortnite'
        TextFr  = 'Graphismes Fortnite avec chaque préréglage, mode de rendu, lancement Epic Games et changement de compte, préréglages de touches, vos touches Fortnite dans le viseur et les overlays.'   # i18n-ok
        Url     = 'https://github.com/Lxpuss/fastconfig-plugins/releases/download/v0.9.4/fortnite-0.9.4.zip'
        Sha256  = ''
    }
)
