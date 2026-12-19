# The internet choice. settings.netChoice: '' = not answered, 'on', 'off' ("No" = FastConfig never connects).
# Not answered: a new install (first run not done) stays offline; someone who updated keeps what they had until they answer.
# The switch the code asks is [NetGate] (src\native\NetGate.cs): Sync-NetGate copies the choice into it. The questions and
# the settings row are in src\app\NetPage.ps1.

function Get-NetChoice {
    $v = ''
    try { $v = [string]$script:Store.settings.netChoice } catch { $v = '' }
    if (@('on', 'off') -ccontains $v) { return $v }
    return ''
}

function Test-NetAllowed {
    if (-not $script:Store -or -not $script:Store.settings) { return $false }
    switch (Get-NetChoice) {
        'on' { return $true }
        'off' { return $false }
    }
    return [bool]$script:Store.settings.firstRunDone
}

# A file on this PC is not the network; everything else (web, shares) needs the choice.
function Test-NetAllowedFor([string]$Url) {
    try { $u = [uri]$Url; if ($u.IsFile -and -not $u.IsUnc) { return $true } } catch { }
    return (Test-NetAllowed)
}

# Returns nothing. Called after the settings are read and after every change of the choice.
function Sync-NetGate { if ('NetGate' -as [type]) { [NetGate]::Allowed = [bool](Test-NetAllowed) } }
