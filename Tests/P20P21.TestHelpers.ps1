# .SYNOPSIS
# Loads the module and runs its device script blocks.
#
# .NOTES
# Dot-source this file in BeforeAll. Positional parameters: none.
#
# Version: 1.0.20261215.0

$script:strModuleFolder = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Module'
Import-Module -Name (Join-Path -Path $script:strModuleFolder -ChildPath 'DeviceInspectorCommon.psd1') -Force

function Invoke-TestBlock {
    # .SYNOPSIS
    # Runs a device script block of the module here, so that the mocks apply.
    param (
        [Parameter(Mandatory = $true)][string]$BlockName,
        [Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][AllowEmptyCollection()][object[]]$ArgumentList
    )
    InModuleScope -ModuleName DeviceInspectorCommon -Parameters @{ BlockName = $BlockName; ArgumentList = $ArgumentList } {
        param($BlockName, $ArgumentList)
        $objBlock = Get-Variable -Name $BlockName -Scope Script -ValueOnly
        & $objBlock @ArgumentList
    }
}
