Set-StrictMode -Version Latest

# The parameters of a catalog action: their definitions, the form of the parameter dialog and
# the check of the entered values. A value reaches the action only as a typed parameter value.
# It is never part of script text or of a command line.

# Names that a parameter of a pack cannot have.
$script:arrP23ReservedName = @('Verbose', 'Debug', 'ErrorAction', 'WarningAction', 'InformationAction', 'ProgressAction', 'ErrorVariable',
    'WarningVariable', 'InformationVariable', 'OutVariable', 'OutBuffer', 'PipelineVariable', 'WhatIf', 'Confirm')

function ConvertTo-DeviceInspectorParameterDefinition {
    # .SYNOPSIS
    # Reads one parameter of a manifest. It throws on a wrong definition.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][AllowNull()][object]$Parameter)

    $strName = [string](Get-DeviceInspectorJsonValue -InputObject $Parameter -Name 'name' -Default '')
    if ($strName -notmatch '^[A-Za-z][A-Za-z0-9_]{0,63}\z' -or $script:arrP23ReservedName -contains $strName) { throw 'A parameter has no valid name.' }
    $strType = [string](Get-DeviceInspectorJsonValue -InputObject $Parameter -Name 'type' -Default 'Text')
    $strType = @('Boolean', 'Choice', 'FilePath', 'Multiline', 'HostList', 'Integer', 'Text') | Where-Object { $_ -eq $strType }
    if (-not $strType) { throw ('The parameter {0} has an unknown type.' -f $strName) }
    $arrChoice = [string[]]@(Get-DeviceInspectorJsonValue -InputObject $Parameter -Name 'choices' -Default @())
    if ($strType -eq 'Choice' -and $arrChoice.Count -eq 0) { throw ('The parameter {0} has no choices.' -f $strName) }
    [pscustomobject]@{
        Name     = $strName
        Label    = [string](Get-DeviceInspectorJsonValue -InputObject $Parameter -Name 'label' -Default $strName)
        Type     = [string]$strType
        Required = [bool](Get-DeviceInspectorJsonValue -InputObject $Parameter -Name 'required' -Default $false)
        Help     = [string](Get-DeviceInspectorJsonValue -InputObject $Parameter -Name 'help' -Default '')
        Choices  = $arrChoice
        Default  = Get-DeviceInspectorJsonValue -InputObject $Parameter -Name 'default'
        Minimum  = Get-DeviceInspectorJsonValue -InputObject $Parameter -Name 'minimum'
        Maximum  = Get-DeviceInspectorJsonValue -InputObject $Parameter -Name 'maximum'
    }
}

function Test-DeviceInspectorParameterValue {
    # .SYNOPSIS
    # Checks the entered values and returns the typed values for the action.
    #
    # .DESCRIPTION
    # A Boolean has three states: $true, $false and not set. A value that is not set is not
    # passed to the action. LocalPath also requires that a file path exists on this computer.
    #
    # .OUTPUTS
    # [pscustomobject] Valid, Values (hashtable), Errors (one line for each problem).
    #
    # .EXAMPLE
    # Test-DeviceInspectorParameterValue -Definition $objAction.Parameters -Value @{ Text = 'a' }
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Definition,
        [Parameter()][hashtable]$Value = @{},
        [Parameter()][switch]$LocalPath
    )

    $hashtableValue = @{}
    $listError = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $arrName = @($Definition | ForEach-Object { $_.Name })
    foreach ($strKey in @($Value.Keys)) {
        if ($arrName -notcontains $strKey) { $listError.Add(('The action has no parameter "{0}".' -f $strKey)) }
    }
    foreach ($objItem in @($Definition)) {
        $objValue = if ($Value.ContainsKey($objItem.Name)) { $Value[$objItem.Name] } else { $objItem.Default }
        if ($null -eq $objValue -or ($objValue -isnot [bool] -and @($objValue).Count -le 1 -and [string]::IsNullOrWhiteSpace([string]$objValue))) {
            if ($objItem.Required) { $listError.Add(('{0} is required.' -f $objItem.Label)) }
            continue
        }
        $strText = [string]$objValue
        switch ($objItem.Type) {
            'Boolean' {
                if ($objValue -is [bool]) { $hashtableValue[$objItem.Name] = $objValue }
                elseif ($strText -in 'true', 'false') { $hashtableValue[$objItem.Name] = ($strText -eq 'true') }
                else { $listError.Add(('{0} must be yes or no.' -f $objItem.Label)) }
            }
            'Choice' {
                $strChoice = @($objItem.Choices | Where-Object { $_ -eq $strText }) | Select-Object -First 1
                if ($null -eq $strChoice) { $listError.Add(('{0} must be one of the choices.' -f $objItem.Label)) }
                else { $hashtableValue[$objItem.Name] = $strChoice }
            }
            'Integer' {
                [long]$intNumber = 0
                if (-not [long]::TryParse($strText, [System.Globalization.NumberStyles]::Integer, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$intNumber)) {
                    $listError.Add(('{0} must be a whole number.' -f $objItem.Label))
                } elseif ($null -ne $objItem.Minimum -and $intNumber -lt [long]$objItem.Minimum) {
                    $listError.Add(('{0} must be {1} or more.' -f $objItem.Label, $objItem.Minimum))
                } elseif ($null -ne $objItem.Maximum -and $intNumber -gt [long]$objItem.Maximum) {
                    $listError.Add(('{0} must be {1} or less.' -f $objItem.Label, $objItem.Maximum))
                } else {
                    $hashtableValue[$objItem.Name] = $intNumber
                }
            }
            'FilePath' {
                if ($strText.Length -gt 260 -or $strText -notmatch '^([A-Za-z]:\\|\\\\[^\\?.]+\\)[^\x00-\x1F"<>|*?]*\z') {
                    $listError.Add(('{0} must be a full file path.' -f $objItem.Label))
                } elseif ($LocalPath -and -not (Test-Path -LiteralPath $strText -PathType Leaf)) {
                    $listError.Add(('{0}: the file does not exist.' -f $objItem.Label))
                } else {
                    $hashtableValue[$objItem.Name] = $strText
                }
            }
            'HostList' {
                $arrHost = @(@($objValue) | ForEach-Object { [string]$_ -split '[\r\n,;]' } | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
                if (@($arrHost | Where-Object { $_ -notmatch '^[A-Za-z0-9_.-]{1,255}\z' }).Count -gt 0) { $listError.Add(('{0} has a wrong device name.' -f $objItem.Label)) }
                elseif ($arrHost.Count -gt 1000) { $listError.Add(('{0} has more than 1000 devices.' -f $objItem.Label)) }
                else { $hashtableValue[$objItem.Name] = [string[]]$arrHost }
            }
            'Multiline' {
                if ($strText.Length -gt 65536 -or $strText -match '[\x00-\x08\x0B\x0C\x0E-\x1F]') { $listError.Add(('{0} is too long or has control characters.' -f $objItem.Label)) }
                else { $hashtableValue[$objItem.Name] = $strText }
            }
            default {
                if ($strText.Length -gt 4096 -or $strText -match '[\x00-\x1F]') { $listError.Add(('{0} is too long or has control characters.' -f $objItem.Label)) }
                else { $hashtableValue[$objItem.Name] = $strText }
            }
        }
    }
    [pscustomobject]@{ Valid = ($listError.Count -eq 0); Values = $hashtableValue; Errors = $listError.ToArray() }
}

function Get-DeviceInspectorParameterForm {
    # .SYNOPSIS
    # Returns what the parameter dialog of an action shows.
    #
    # .EXAMPLE
    # Get-DeviceInspectorParameterForm -Action $objAction -ComputerName 'WS01'
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][pscustomobject]$Action,
        [Parameter()][AllowEmptyString()][string]$ComputerName = ''
    )

    $strTarget = 'this computer'
    if ($ComputerName) { $strTarget = $ComputerName }
    [pscustomobject]@{
        Header = '{0} on {1}' -f $Action.Name, $strTarget
        Fields = @($Action.Parameters | ForEach-Object {
                [pscustomobject]@{
                    Name     = $_.Name
                    Label    = $(if ($_.Required) { '{0} (required)' -f $_.Label } else { $_.Label })
                    Type     = $_.Type
                    Required = $_.Required
                    Help     = $_.Help
                    Choices  = $_.Choices
                    Value    = $_.Default
                    Browse   = ($_.Type -eq 'FilePath')
                }
            })
    }
}
