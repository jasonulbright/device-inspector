<#
.SYNOPSIS
    Shows the users who run a desktop on the device.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$users = @(@(foreach ($process in @(Get-CimInstance -ClassName 'Win32_Process' -Filter "Name = 'explorer.exe'")) {
            $owner = Invoke-CimMethod -InputObject $process -MethodName 'GetOwner'
            if ($owner.User) { '{0}\{1}' -f $owner.Domain, $owner.User }
        }) | Sort-Object -Unique)
if ($users.Count -gt 0) { $users } else { 'No user has a desktop on this device.' }
