Set-StrictMode -Version Latest

# The parameters of a library script. The Scripts page runs a script by name and passes only the values that this file
# builds. A script with a mandatory parameter that the page cannot fill is not runnable from the page. Dot-sourced after
# DeviceInspector.P22.ScriptLibrary.ps1; the Client Reinstall values come from DeviceInspector.P27.Reinstall.ps1.

# The one script that the page fills: the shipped script that reinstalls the client takes the Client Reinstall values.
$script:strP22ReinstallScript = 'DO/Reinstall the client.ps1'

function Get-DeviceInspectorScriptMandatoryParameter {
    # .SYNOPSIS
    # Returns the names of the mandatory parameters of the param block of a script.
    #
    # .DESCRIPTION
    # Reads the text with the PowerShell parser and runs nothing. A parameter counts when it has a Parameter attribute
    # with Mandatory set to $true, or with Mandatory and no value. Parameter sets are not read: a parameter that is
    # mandatory in one set counts.
    #
    # .PARAMETER Text
    # The text of the script.
    #
    # .EXAMPLE
    # Get-DeviceInspectorScriptMandatoryParameter -Text 'param([Parameter(Mandatory = $true)][string]$Name)'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string[]]
    #
    # .NOTES
    # Positional parameters: none.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string[]], [System.Array])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text
    )

    $arrError = $null
    $objAst = [System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$null, [ref]$arrError)
    $listName = New-Object -TypeName 'System.Collections.Generic.List[string]'
    if ($null -ne $objAst.ParamBlock) {
        foreach ($objParameter in $objAst.ParamBlock.Parameters) {
            foreach ($objAttribute in $objParameter.Attributes) {
                if ($objAttribute -isnot [System.Management.Automation.Language.AttributeAst] -or $objAttribute.TypeName.Name -ne 'Parameter') { continue }
                foreach ($objNamed in $objAttribute.NamedArguments) {
                    if ($objNamed.ArgumentName -ne 'Mandatory') { continue }
                    if ($objNamed.ExpressionOmitted -or $objNamed.Argument.Extent.Text -eq '$true' -or $objNamed.Argument.Extent.Text -eq '1') {
                        $listName.Add($objParameter.Name.VariablePath.UserPath)
                    }
                }
            }
        }
    }
    , [string[]]@($listName | Select-Object -Unique)
}

function Get-DeviceInspectorScriptParameter {
    # .SYNOPSIS
    # Returns the parameter values that the Scripts page passes to a script, or the reason it cannot run the script.
    #
    # .DESCRIPTION
    # A script with no mandatory parameter runs with no parameter. The shipped script that reinstalls the client takes
    # the Client Reinstall values of the settings (Get-DeviceInspectorClientReinstallParameter). A management point or a
    # site code that the person enters on the Setup part of the Maintenance page replaces the saved one. A script with
    # any other mandatory parameter is not runnable from the page, because the page has no field for the value.
    #
    # Kind is None (no mandatory parameter), Supplied (the page fills them), Missing (the page fills them, but a value
    # is empty or not valid) or Unsupported (the page cannot fill them).
    #
    # .PARAMETER Script
    # An entry of Get-DeviceInspectorScriptLibrary or New-DeviceInspectorEditorScript.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .PARAMETER ManagementPoint
    # A management point that replaces the saved one.
    #
    # .PARAMETER SiteCode
    # A site code that replaces the saved one.
    #
    # .EXAMPLE
    # Get-DeviceInspectorScriptParameter -Script $objScript -Settings $hashtablePrefs
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject]
    #
    # .NOTES
    # Positional parameters: none.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][pscustomobject]$Script,
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$ManagementPoint = '',
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$SiteCode = ''
    )

    $arrMandatory = @()
    if ($null -ne $Script.PSObject.Properties['MandatoryParameter']) { $arrMandatory = @($Script.MandatoryParameter | Where-Object { $_ }) }
    $scriptBlockResult = {
        param ($strKind, $strReason, $hashtableValue)
        [pscustomobject]@{
            Kind      = $strKind
            Runnable  = ($strKind -in 'None', 'Supplied')
            Reason    = $strReason
            Parameter = $hashtableValue
            Mandatory = [string[]]$arrMandatory
        }
    }
    if ($arrMandatory.Count -eq 0) { return (& $scriptBlockResult 'None' '' @{}) }

    $boolReinstall = $null -ne $Script.PSObject.Properties['Tier'] -and $Script.Tier -eq 'Shipped' -and
        $null -ne $Script.PSObject.Properties['RelativePath'] -and $Script.RelativePath -eq $script:strP22ReinstallScript
    if (-not $boolReinstall) {
        $strReason = 'The Scripts page cannot run "{0}". The script needs a value for {1}, and the page has no field for it. Run the script in a PowerShell console on the device.' -f $Script.Name, ($arrMandatory -join ', ')
        return (& $scriptBlockResult 'Unsupported' $strReason @{})
    }

    $hashtableValue = Get-DeviceInspectorClientReinstallParameter -Settings $Settings
    if ($ManagementPoint.Trim()) { $hashtableValue['ManagementPoint'] = $ManagementPoint.Trim() }
    if ($SiteCode.Trim()) { $hashtableValue['SiteCode'] = $SiteCode.Trim() }
    $arrBad = @()
    if (-not $hashtableValue.ContainsKey('ManagementPoint') -or [string]$hashtableValue['ManagementPoint'] -notmatch '^[A-Za-z0-9_.-]{1,255}\z') { $arrBad += 'the management point' }
    if (-not $hashtableValue.ContainsKey('SiteCode') -or [string]$hashtableValue['SiteCode'] -notmatch '^[A-Za-z0-9]{3}\z') { $arrBad += 'the site code' }
    if ($arrBad.Count -gt 0) {
        $strReason = 'The script "{0}" needs {1}. Enter the Client Reinstall values in Options, or the management point and the site code in the Setup part of the Maintenance page. Nothing ran.' -f $Script.Name, ($arrBad -join ' and ')
        return (& $scriptBlockResult 'Missing' $strReason @{})
    }
    & $scriptBlockResult 'Supplied' '' $hashtableValue
}
