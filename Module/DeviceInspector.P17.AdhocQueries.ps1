Set-StrictMode -Version Latest

# Named queries of the WMI browser. A query is data: a namespace, a class, the properties
# to show and, optionally, property values that an instance must have. It holds no script
# and no query text. The module dot-sources this file after the WMI browser file.

#region Public functions

function Get-DeviceInspectorAdhocQuery {
    # .SYNOPSIS
    # Lists the built-in named queries.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorAdhocQuery).Name
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Name, Namespace, ClassName, Property, Match.
    #
    # .NOTES
    # Version: 1.0.20261215.0
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ()

    process {
        $scriptBlockNew = {
            param([string]$Name, [string]$Namespace, [string]$ClassName, [string[]]$Property, [hashtable]$Match)
            [pscustomobject]@{ Name = $Name; Namespace = $Namespace; ClassName = $ClassName; Property = $Property; Match = $Match }
        }
        $strInventory = 'root\ccm\InvAgt'
        & $scriptBlockNew 'Operating System' 'root\cimv2' 'Win32_OperatingSystem' @('Caption') @{}
        & $scriptBlockNew 'OS Version' 'root\cimv2' 'Win32_OperatingSystem' @('Version') @{}
        & $scriptBlockNew 'OS Architecture' 'root\cimv2' 'Win32_OperatingSystem' @('OSArchitecture') @{}
        & $scriptBlockNew 'PC Manufacturer' 'root\cimv2' 'Win32_ComputerSystem' @('Manufacturer', 'Model') @{}
        # The inventory action IDs: 001 hardware, 002 software, 003 discovery data.
        & $scriptBlockNew 'LastHWInv' $strInventory 'InventoryActionStatus' @('LastCycleStartedDate', 'LastReportDate') @{ InventoryActionID = '{00000000-0000-0000-0000-000000000001}' }
        & $scriptBlockNew 'LastSWInv' $strInventory 'InventoryActionStatus' @('LastCycleStartedDate', 'LastReportDate') @{ InventoryActionID = '{00000000-0000-0000-0000-000000000002}' }
        & $scriptBlockNew 'LastDDR' $strInventory 'InventoryActionStatus' @('LastCycleStartedDate', 'LastReportDate') @{ InventoryActionID = '{00000000-0000-0000-0000-000000000003}' }
        # Schedule 021 requests the machine policy assignments.
        & $scriptBlockNew 'LastMachinePolicyRequest' 'root\ccm\Scheduler' 'CCM_Scheduler_History' @('LastTriggerTime') @{ ScheduleID = '{00000000-0000-0000-0000-000000000021}' }
        & $scriptBlockNew 'LastReboot' 'root\cimv2' 'Win32_OperatingSystem' @('LastBootUpTime') @{}
        & $scriptBlockNew 'InstallDate' 'root\cimv2' 'Win32_OperatingSystem' @('InstallDate') @{}
        # UserName is the console user only. A Remote Desktop user is not in it.
        & $scriptBlockNew 'CurrentUser' 'root\cimv2' 'Win32_ComputerSystem' @('UserName') @{}
        & $scriptBlockNew 'PrimaryUsers' 'root\ccm\CIModels' 'CCM_PrimaryUser' @('User') @{}
        & $scriptBlockNew 'FreeDiskSpace on C:' 'root\cimv2' 'Win32_LogicalDisk' @('FreeSpace') @{ DeviceID = 'C:' }
        & $scriptBlockNew 'DiskSpace on C:' 'root\cimv2' 'Win32_LogicalDisk' @('Size') @{ DeviceID = 'C:' }
        & $scriptBlockNew 'Running Executions' 'root\ccm\SoftMgmtAgent' 'CCM_ExecutionRequestEx' @('ContentID', 'ProgramID', 'AdvertID', 'State', 'RunningState') @{}
        & $scriptBlockNew 'BIOS Version' 'root\cimv2' 'Win32_BIOS' @('SMBIOSBIOSVersion') @{}
    }
}

function Invoke-DeviceInspectorAdhocQuery {
    # .SYNOPSIS
    # Runs one named query on a device. Read only.
    #
    # .DESCRIPTION
    # Reads the class of the query with Get-DeviceInspectorWmiInstance, keeps the
    # instances that have the values of Match, and returns the properties of the query.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Name
    # The name of the query.
    #
    # .PARAMETER Definition
    # Optional. Added queries, for example from the settings: objects with Name,
    # Namespace, ClassName, Property and optionally Match. One with the name of a
    # built-in query replaces it.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Invoke-DeviceInspectorAdhocQuery -ComputerName 'WS01' -Name 'BIOS Version').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, Name, Items (one object for each
    # instance), Text, Problems, ProblemDetail.
    #
    # .NOTES
    # A definition with a name outside the patterns of the browser throws before the
    # function connects.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [object[]]$Definition = @(),

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $objQuery = @(@($Definition) + @(Get-DeviceInspectorAdhocQuery) | Where-Object { $_.Name -eq $Name }) | Select-Object -First 1
        if ($null -eq $objQuery) {
            throw ('There is no query with the name "{0}".' -f $Name)
        }
        $arrProperty = [string[]]@($objQuery.Property)
        if (@($arrProperty | Where-Object { $_ -notmatch $script:strWmiClassPattern }).Count -gt 0 -or $arrProperty.Count -eq 0) {
            throw ('The query "{0}" has no valid property names.' -f $Name)
        }
        $hashtableMatch = @{}
        $objMatch = $objQuery.PSObject.Properties['Match']
        if ($null -ne $objMatch -and $null -ne $objMatch.Value) {
            if ($objMatch.Value -is [System.Collections.IDictionary]) {
                foreach ($objKey in $objMatch.Value.Keys) { $hashtableMatch[[string]$objKey] = [string]$objMatch.Value[$objKey] }
            } else {
                foreach ($objKey in $objMatch.Value.PSObject.Properties) { $hashtableMatch[$objKey.Name] = [string]$objKey.Value }
            }
        }
        $hashtableRead = @{
            ComputerName = $ComputerName
            Namespace    = [string]$objQuery.Namespace
            ClassName    = [string]$objQuery.ClassName
            Maximum      = 5000
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        $objRead = Get-DeviceInspectorWmiInstance @hashtableRead

        $arrItem = @(foreach ($objInstance in $objRead.Items) {
                $hashtableValue = @{}
                foreach ($objProperty in $objInstance.Properties) { $hashtableValue[$objProperty.Name] = $objProperty.Value }
                if (@($hashtableMatch.Keys | Where-Object { [string]$hashtableValue[$_] -ne $hashtableMatch[$_] }).Count -gt 0) {
                    continue
                }
                $orderedRow = [ordered]@{}
                foreach ($strProperty in $arrProperty) { $orderedRow[$strProperty] = $hashtableValue[$strProperty] }
                [pscustomobject]$orderedRow
            })
        $strText = @(foreach ($objItem in $arrItem) {
                @($objItem.PSObject.Properties | ForEach-Object { [string]$_.Value }) -join ', '
            }) -join [Environment]::NewLine
        if ([string]::IsNullOrWhiteSpace(($strText -replace ',', '')) -and $objRead.Problems.Count -eq 0) {
            $strText = 'No value on the device.'
        }
        [pscustomobject]@{
            ComputerName  = $ComputerName
            Name          = [string]$objQuery.Name
            Items         = [object[]]$arrItem
            Text          = $strText
            Problems      = $objRead.Problems
            ProblemDetail = $objRead.ProblemDetail
        }
    }
}

#endregion Public functions
