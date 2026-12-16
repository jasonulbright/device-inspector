<#
.SYNOPSIS
    Uninstalls the client, deletes its folder and identity, and installs it again for the given site.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Za-z0-9]{3}$')]
    [string]$SiteCode,

    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Za-z0-9_.-]+$')]
    [string]$ManagementPoint,

    [Parameter()]
    [string]$Source
)

$ErrorActionPreference = 'Stop'
$setup = Join-Path -Path $env:windir -ChildPath 'ccmsetup\ccmsetup.exe'
"Site code: $SiteCode. Management point: $ManagementPoint. Source: $(if ($Source) { $Source } else { 'management point' })."
if (-not (Test-Path -LiteralPath $setup)) { throw "$setup does not exist." }
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Uninstall and install the client')) {
    Start-Process -FilePath $setup -ArgumentList '/uninstall' -Wait
    foreach ($path in (Join-Path -Path $env:windir -ChildPath 'CCM'), (Join-Path -Path $env:windir -ChildPath 'SMSCFG.ini')) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Continue }
    }
    $arguments = @("/mp:$ManagementPoint", "SMSSITECODE=$SiteCode", 'RESETKEYINFORMATION=TRUE')
    if ($Source) { $arguments = @("/source:`"$Source`"") + $arguments }
    Start-Process -FilePath $setup -ArgumentList $arguments
    'Started client setup.'
}
