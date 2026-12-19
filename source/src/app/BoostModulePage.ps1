# The lines of a PC boost module page (src\core\SplitModules.ps1 groups boostcpu / boostwin / boostnet; the page frame is in
# src\app\SplitModulePage.ps1). Each line: the switch (Activate does it), one plain sentence, and its own setting where it
# has one (DNS provider, apps to close).

function Build-BoostGroup($Pg, $H, [int]$Y) {
    $g = Get-SplitGroup $H.Gid
    $plain = @($g.Parts | Where-Object { $_ -ne 'fastdns' -and $_ -ne 'closeapps' })
    if ($plain.Count) {
        $c = Add-Card $Pg '' 40 $Y 760 (20 + 54 * $plain.Count)
        $ry = 12
        foreach ($part in $plain) {
            $d = Get-BoostModuleDef $part
            [void](Add-GroupSwitch $c $H $part (Tx $d.Title) $ry 560)
            [void](Add-Text $c (Tx $d.Desc) 75 ($ry + 27) 660 20 8.5 'Muted')
            $ry += 54
        }
        $Y += $c.Height + 16
    }
    if ($H.Gid -eq 'boostnet') { $Y = Add-BoostDnsCard $Pg $H $Y; $Y = Add-BoostAppsCard $Pg $H $Y }
    return $Y
}

$script:BoostDnsKeys = @('cloudflare', 'google', 'quad9')
function Add-BoostDnsCard($Pg, $H, [int]$Y) {
    $d = Get-BoostModuleDef 'fastdns'
    $c = Add-Card $Pg '' 40 $Y 760 112
    [void](Add-GroupSwitch $c $H 'fastdns' (Tx $d.Title) 12 290)
    $sg = Add-GroupSegmented $c @($script:BoostDnsKeys | ForEach-Object { $script:OptDnsNames[$_] }) 330 10 408
    $sg.AccessibleName = Tx 'DNS to use'
    $sg.Add_SelectedChanged({ if (-not $script:Loading -and $this.SelectedIndex -ge 0) { Set-BoostDnsProvider $script:BoostDnsKeys[$this.SelectedIndex] } })
    $H.Dns = $sg
    [void](Add-Text $c (Tx $d.Desc) 75 47 660 20 8.5 'Muted')
    $H.DnsNote = Add-Text $c '' 75 74 660 20 8.5 'Muted'
    return ($Y + $c.Height + 16)
}
function Set-BoostDnsProvider([string]$Key) {
    $s = $script:Store.settings
    Set-ModProp $s 'optDnsLast' $Key
    $cur = [string](Get-ModProp $s 'optDns')
    if ($cur -and $cur -ne 'auto') { Set-OptDnsChoice $Key } else { Save-Store }   # in use now: switched at once
    if (-not (Test-SplitPartOn 'fastdns')) { Invoke-GroupPart 'boostnet' 'fastdns' $true } else { Update-GroupViews 'boostnet' }
}

function Add-BoostAppsCard($Pg, $H, [int]$Y) {
    $d = Get-BoostModuleDef 'closeapps'
    $c = Add-Card $Pg '' 40 $Y 760 320
    [void](Add-GroupSwitch $c $H 'closeapps' (Tx $d.Title) 12 560)
    [void](Add-Text $c (Tx $d.Desc) 75 39 660 20 8.5 'Muted')
    $list = New-Object RichList; $list.SetBounds(16, 68, 420, 190); $list.ItemH = 46; $list.Empty = (Tx 'No apps yet.'); $c.Controls.Add($list)
    $H.Apps = $list
    $list.Add_SelectionChangeCommitted({ $hh = Get-GroupPageState 'boostnet'; $hh.AppDel.Enabled = ($hh.Apps.SelectedIndex -ge 0) })
    $a = Add-Btn $c (Tx 'Add app') 16 270 110 30
    $a.Add_Click({ Select-OptKillApp; Update-GroupViews 'boostnet' })
    $n = Add-Btn $c (Tx 'Add by name') 134 270 150 30
    $n.Add_Click({ Read-OptKillName; Update-GroupViews 'boostnet' })
    $r = Add-Btn $c (Tx 'Remove') 292 270 110 30
    $r.Add_Click({ $hh = Get-GroupPageState 'boostnet'; $i = $hh.Apps.SelectedIndex; if ($i -ge 0 -and $i -lt $hh.Apps.Items.Count) { [void](Remove-OptKillApp ([string]$hh.Apps.Items[$i].Title)); Update-GroupViews 'boostnet' } })
    $H.AppDel = $r
    $H.Reopen = Add-Switch $c (Tx 'Reopen when done') 450 74 296
    $H.Force = Add-Switch $c (Tx 'Force close after 8 s') 450 114 296
    [void](Add-Text $c (Tx 'Apps hidden in the tray only close this way.') 508 142 230 38 8.5 'Muted')
    $H.Reopen.Add_CheckedChanged({ if (-not $script:Loading) { Set-PerfSettingValue 'optReopen' ([bool]$this.Checked); Save-Store } })
    $H.Force.Add_CheckedChanged({ if (-not $script:Loading) { Set-PerfSettingValue 'optKillForce' ([bool]$this.Checked); Save-Store } })
    [void](Add-Text $c (Tx 'Never closed: Windows, FastConfig, the game and anti-cheat.') 450 204 290 54 8.5 'Muted')
    return ($Y + $c.Height + 16)
}

# (called inside Sync-GroupPage: $script:Loading is set)
function Sync-BoostGroup($H) {
    $s = $script:Store.settings
    if ($H.Dns) {
        $k = [string](Get-ModProp $s 'optDns'); if (-not $k -or $k -eq 'auto') { $k = [string](Get-ModProp $s 'optDnsLast') }
        $H.Dns.SetSelectedSilently([Math]::Max(0, [Array]::IndexOf([string[]]$script:BoostDnsKeys, $k)))
        $H.DnsNote.Text = if (Test-BoostModuleLocked 'fastdns') { Tx 'Needs FastConfig started as administrator.' } else { '' }
    }
    if ($H.Apps) {
        $H.Reopen.Checked = ConvertTo-StrictBool $(if ($null -eq (Get-OptSetting 'optReopen')) { $true } else { Get-OptSetting 'optReopen' })
        $H.Force.Checked = Test-OptStrict 'optKillForce'
        $sel = $H.Apps.SelectedIndex
        $H.Apps.Clear()
        foreach ($n in @(Get-OptKillList)) { $H.Apps.AddApp($n, $(if ((Get-OptProtection $n) -eq 'launcher') { Tx 'Launcher' } else { '' }), $n, '', $false) }
        $H.Apps.Done()
        $H.Apps.SelectedIndex = [Math]::Min($sel, $H.Apps.Items.Count - 1)
        $H.AppDel.Enabled = ($H.Apps.SelectedIndex -ge 0)
    }
}
