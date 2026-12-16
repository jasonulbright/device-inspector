# The menu entry in the Configuration Manager console: one action XML file in the folder
# of each device list node. The node identifiers are the NamespaceGuid values of the
# device result views in AssetManagementNode.xml and ConnectedConsole.xml of the console:
# Devices, and the members of a collection.

$script:arrConsoleDeviceNode = @('ed9dee86-eadd-4ac8-82a1-7234a4646e62', '3fd01cd1-9e01-461e-92cd-94866b8d1f39')
$script:strConsoleActionFile = 'DeviceInspector.xml'

function Get-DeviceInspectorConsoleFolder {
    # .SYNOPSIS
    # Returns the AdminConsole folder of this computer, or an empty text.
    #
    # .EXAMPLE
    # Get-DeviceInspectorConsoleFolder
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    if (-not $env:SMS_ADMIN_UI_PATH) { return '' }
    # The variable holds AdminConsole\bin\i386.
    Split-Path -Path (Split-Path -Path $env:SMS_ADMIN_UI_PATH.TrimEnd('\') -Parent) -Parent
}

function Register-DeviceInspectorConsoleExtension {
    # .SYNOPSIS
    # Adds Device Inspector to the right-click menu of devices in the Configuration Manager console.
    #
    # .DESCRIPTION
    # Writes files under the console folder, which needs administrator rights. Restart the
    # console to see the entry. The action starts the start script with -ComputerName, so
    # nothing is written while that script has no ComputerName parameter.
    #
    # .PARAMETER ConsoleFolder
    # The AdminConsole folder.
    #
    # .PARAMETER ApplicationPath
    # The application folder.
    #
    # .PARAMETER DryRun
    # Return the files and write nothing.
    #
    # .EXAMPLE
    # Register-DeviceInspectorConsoleExtension -DryRun
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][AllowEmptyString()][string]$ConsoleFolder = (Get-DeviceInspectorConsoleFolder),
        [Parameter()][string]$ApplicationPath = (Split-Path -Path $PSScriptRoot -Parent),
        [Parameter()][switch]$DryRun
    )

    $strRoot = if ($ConsoleFolder) { Join-Path -Path $ConsoleFolder -ChildPath 'XmlStorage' } else { '' }
    if (-not $strRoot -or -not (Test-Path -LiteralPath $strRoot -PathType Container)) {
        return [pscustomobject]@{ Succeeded = $false; Message = 'The Configuration Manager console is not found on this computer.'; Files = @(); Detail = '' }
    }
    $strScript = Join-Path -Path $ApplicationPath -ChildPath 'start-deviceinspector.ps1'
    $boolAccepts = $false
    if (Test-Path -LiteralPath $strScript -PathType Leaf) {
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($strScript, [ref]$null, [ref]$null)
        if ($null -ne $objAst.ParamBlock) {
            $boolAccepts = @($objAst.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'ComputerName' }).Count -gt 0
        }
    }
    if (-not $boolAccepts) {
        return [pscustomobject]@{ Succeeded = $false; Message = 'This version cannot open a device from the console. No menu entry is added.'; Files = @(); Detail = ('{0} has no ComputerName parameter.' -f $strScript) }
    }
    $strParameter = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -ComputerName "##SUB:Name##"' -f $strScript
    $strXml = @(
        '<ActionDescription Class="Executable" DisplayName="Device Inspector" MnemonicDisplayName="Device Inspector" Description="Open this device in Device Inspector">'
        '  <ShowOn>'
        '    <string>ContextMenu</string>'
        '    <string>DefaultHomeTab</string>'
        '  </ShowOn>'
        '  <Executable>'
        '    <FilePath>powershell.exe</FilePath>'
        ('    <Parameters>{0}</Parameters>' -f [System.Security.SecurityElement]::Escape($strParameter))
        '  </Executable>'
        '</ActionDescription>'
    ) -join "`r`n"
    $listFile = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        foreach ($strNode in $script:arrConsoleDeviceNode) {
            $strFolder = Join-Path -Path $strRoot -ChildPath "Extensions\Actions\$strNode"
            $strFile = Join-Path -Path $strFolder -ChildPath $script:strConsoleActionFile
            if (-not $DryRun) {
                $null = New-Item -ItemType Directory -Path $strFolder -Force -ErrorAction Stop
                Set-Content -LiteralPath $strFile -Value $strXml -Encoding UTF8 -ErrorAction Stop
            }
            $listFile.Add($strFile)
        }
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Message = 'The console menu entry cannot be written. Run as administrator.'; Files = $listFile.ToArray(); Detail = [string]$_.Exception.Message }
    }
    $strMessage = if ($DryRun) { 'Dry run: nothing is written.' } else { 'The menu entry is added. Restart the Configuration Manager console.' }
    [pscustomobject]@{ Succeeded = $true; Message = $strMessage; Files = $listFile.ToArray(); Detail = '' }
}

function Unregister-DeviceInspectorConsoleExtension {
    # .SYNOPSIS
    # Removes the menu entry. Deletes only the files of Device Inspector and a folder that they leave empty.
    #
    # .PARAMETER ConsoleFolder
    # The AdminConsole folder.
    #
    # .PARAMETER DryRun
    # Return the files and delete nothing.
    #
    # .EXAMPLE
    # Unregister-DeviceInspectorConsoleExtension
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][AllowEmptyString()][string]$ConsoleFolder = (Get-DeviceInspectorConsoleFolder),
        [Parameter()][switch]$DryRun
    )

    if (-not $ConsoleFolder -or -not (Test-Path -LiteralPath $ConsoleFolder -PathType Container)) {
        return [pscustomobject]@{ Succeeded = $false; Message = 'The Configuration Manager console is not found on this computer.'; Files = @(); Detail = '' }
    }
    $listFile = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        foreach ($strNode in $script:arrConsoleDeviceNode) {
            $strFolder = Join-Path -Path $ConsoleFolder -ChildPath "XmlStorage\Extensions\Actions\$strNode"
            $strFile = Join-Path -Path $strFolder -ChildPath $script:strConsoleActionFile
            if (-not (Test-Path -LiteralPath $strFile -PathType Leaf)) { continue }
            if (-not $DryRun) {
                Remove-Item -LiteralPath $strFile -Force -ErrorAction Stop
                if (@(Get-ChildItem -LiteralPath $strFolder -Force).Count -eq 0) { Remove-Item -LiteralPath $strFolder -Force -ErrorAction Stop }
            }
            $listFile.Add($strFile)
        }
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Message = 'The console menu entry cannot be removed. Run as administrator.'; Files = $listFile.ToArray(); Detail = [string]$_.Exception.Message }
    }
    $strMessage = if ($listFile.Count -eq 0) { 'There is no menu entry.' } elseif ($DryRun) { 'Dry run: nothing is deleted.' } else { 'The menu entry is removed. Restart the Configuration Manager console.' }
    [pscustomobject]@{ Succeeded = $true; Message = $strMessage; Files = $listFile.ToArray(); Detail = '' }
}
