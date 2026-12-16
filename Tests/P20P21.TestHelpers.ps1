# .SYNOPSIS
# Loads the module with the P20 and P21 files in module scope and runs device script blocks.
#
# .NOTES
# Dot-source this file in BeforeAll. Positional parameters: none.
#
# Version: 1.0.20261215.0

$script:strModuleFolder = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Module'
$script:arrNewFile = @('DeviceInspector.P20.Guard.ps1', 'DeviceInspector.P20.Maintenance.ps1', 'DeviceInspector.P20.Repair.ps1', 'DeviceInspector.P20.ClientSetup.ps1', 'DeviceInspector.P21.Collections.ps1', 'DeviceInspector.P21.DeviceLookup.ps1')
Import-Module -Name (Join-Path -Path $script:strModuleFolder -ChildPath 'DeviceInspectorCommon.psd1') -Force
foreach ($strNewFile in $script:arrNewFile) {
    . (Get-Module -Name DeviceInspectorCommon) { param($strPath) . $strPath } (Join-Path -Path $script:strModuleFolder -ChildPath $strNewFile)
}

# The new files are not exported by the module. A function made from the script block
# of a module function runs in the module scope, so the mocks apply to its calls.
foreach ($strNewFile in $script:arrNewFile) {
    $objAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $script:strModuleFolder -ChildPath $strNewFile), [ref]$null, [ref]$null)
    foreach ($objFunction in $objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
        $objBody = & (Get-Module -Name DeviceInspectorCommon) { param($strName) (Get-Command -Name $strName -CommandType Function).ScriptBlock } $objFunction.Name
        Set-Item -Path ('function:script:{0}' -f $objFunction.Name) -Value $objBody
    }
}

function Invoke-TestBlock {
    # .SYNOPSIS
    # Runs a device script block of the module here, so that the mocks apply.
    param (
        [Parameter(Mandatory = $true)][string]$BlockName,
        [Parameter(Mandatory = $true)][AllowEmptyString()][AllowEmptyCollection()][object[]]$ArgumentList
    )
    InModuleScope -ModuleName DeviceInspectorCommon -Parameters @{ BlockName = $BlockName; ArgumentList = $ArgumentList } {
        param($BlockName, $ArgumentList)
        $objBlock = Get-Variable -Name $BlockName -Scope Script -ValueOnly
        & $objBlock @ArgumentList
    }
}
