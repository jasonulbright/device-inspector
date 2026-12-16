<#
.SYNOPSIS
    Starts WinRM and enables the Windows Firewall rules for WinRM and WMI on domain and private networks. It keeps the firewall and UAC remote restrictions as they are.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$service = Get-Service -Name 'WinRM'
"WinRM: $($service.Status), start type $($service.StartType)."
foreach ($setting in @(Get-NetFirewallProfile)) { "Firewall profile $($setting.Name): enabled $($setting.Enabled)." }
$rules = @(Get-NetFirewallRule -DisplayGroup 'Windows Remote Management', 'Windows Management Instrumentation (WMI)' -ErrorAction SilentlyContinue | Where-Object { "$($_.Enabled)" -ne 'True' -and "$($_.Profile)" -notmatch 'Public|Any' })
"Disabled rules for domain and private networks: $($rules.Count)."
if ($PSCmdlet.ShouldProcess('WinRM', 'Set automatic start and start')) {
    Set-Service -Name 'WinRM' -StartupType Automatic
    Start-Service -Name 'WinRM'
}
if ($rules.Count -gt 0 -and $PSCmdlet.ShouldProcess("$($rules.Count) firewall rules", 'Enable')) {
    $rules | Enable-NetFirewallRule
    "Enabled $($rules.Count) rules."
}
