<#
.SYNOPSIS
    Sets the LEDBAT congestion provider for HTTP and HTTPS on a distribution point.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$setting = Get-NetTCPSetting -SettingName 'InternetCustom'
"Congestion provider of InternetCustom: $($setting.CongestionProvider)."
if ("$($setting.CongestionProvider)" -eq 'LEDBAT') { 'LEDBAT is on.'; return }
if ($PSCmdlet.ShouldProcess('InternetCustom', 'Set LEDBAT and add port filters')) {
    Set-NetTCPSetting -SettingName 'InternetCustom' -CongestionProvider LEDBAT
    foreach ($port in 80, 443) {
        $null = New-NetTransportFilter -SettingName 'InternetCustom' -LocalPortStart $port -LocalPortEnd $port -RemotePortStart 0 -RemotePortEnd 65535
    }
    'Set LEDBAT.'
}
