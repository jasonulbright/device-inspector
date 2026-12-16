<#
.SYNOPSIS
    Shows the software update source and content version of the client.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$sources = @(Get-CimInstance -Namespace 'root\ccm\SoftwareUpdates\WUAHandler' -ClassName 'CCM_UpdateSource' -ErrorAction SilentlyContinue)
if ($sources.Count -gt 0) {
    foreach ($source in $sources) { "Content location: $($source.ContentLocation). Content version: $($source.ContentVersion)." }
    return
}
$policy = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' -ErrorAction SilentlyContinue
if ($policy.WUServer) { "The client reports no update source. Policy WSUS server: $($policy.WUServer)." }
else { 'No update source and no policy WSUS server.' }
