Set-StrictMode -Version Latest

# Microsoft Application Virtualization (App-V) 4.6 client on one device. Dot-source this file in the
# module after DeviceInspectorActions.ps1: it uses New-DeviceInspectorActionRecord,
# Invoke-ActionOnDevice and Invoke-ActionDeviceRead. The read goes through the WMI namespace of the
# App-V client on the device. A change runs sftmime.exe of the App-V client on the device. Every change
# has a dry run that checks the item and the program and starts nothing. No name reaches a command
# line before the device has found it in the client WMI classes.

#region Remote script blocks

# Runs on the device. Reads the applications, the packages and the cache setting.
$script:scriptBlockAppVRead = {
    $ErrorActionPreference = 'Stop'
    $arrItem = @()
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strNamespace = 'root\microsoft\appvirt\client'
    try {
        $null = Get-CimClass -Namespace $strNamespace -ClassName 'Application' -ErrorAction Stop
    } catch {
        return [pscustomobject]@{ Items = @(); Problems = @('The App-V 4.6 client is not installed on this device.'); ProblemDetail = @([string]$_.Exception.Message) }
    }
    # One new object per row. A copy of a shared object makes the final array of the block fail.
    $scriptBlockNewItem = { param([string]$Kind, [string]$Name) [pscustomobject]@{ Kind = $Kind; Name = $Name; Version = ''; PackageGuid = ''; Loading = $null; RunningCount = $null; LastLaunch = $null; CachedOsdPath = ''; OriginalOsdPath = ''; SftPath = ''; TotalSize = $null; CachedSize = $null; CachedPercentage = $null; InUse = $null; Locked = $null; Value = '' } }
    try {
        foreach ($objRow in @(Get-CimInstance -Namespace $strNamespace -ClassName 'Application' -ErrorAction Stop)) {
            $objItem = & $scriptBlockNewItem 'Application' ([string]$objRow.Name)
            $objItem.Version = [string]$objRow.Version
            $objItem.PackageGuid = [string]$objRow.PackageGUID
            $objItem.Loading = [bool]$objRow.Loading
            $objItem.RunningCount = [int64]$objRow.GlobalRunningCount
            $objItem.LastLaunch = $objRow.LastLaunchOnSystem
            $objItem.CachedOsdPath = [string]$objRow.CachedOsdPath
            $objItem.OriginalOsdPath = [string]$objRow.OriginalOsdPath
            $arrItem += $objItem
        }
    } catch {
        $listProblem.Add('The App-V applications cannot be read. The log file has the reason.')
        $listDetail.Add(('Application: {0}' -f $_.Exception.Message))
    }
    try {
        foreach ($objRow in @(Get-CimInstance -Namespace $strNamespace -ClassName 'Package' -ErrorAction Stop)) {
            $objItem = & $scriptBlockNewItem 'Package' ([string]$objRow.Name)
            $objItem.Version = [string]$objRow.Version
            $objItem.PackageGuid = [string]$objRow.PackageGUID
            $objItem.SftPath = [string]$objRow.SftPath
            $objItem.TotalSize = $objRow.TotalSize
            $objItem.CachedSize = $objRow.CachedSize
            $objItem.CachedPercentage = $objRow.CachedPercentage
            $objItem.InUse = [bool]$objRow.InUse
            $objItem.Locked = [bool]$objRow.Locked
            $arrItem += $objItem
        }
    } catch {
        $listProblem.Add('The App-V packages cannot be read. The log file has the reason.')
        $listDetail.Add(('Package: {0}' -f $_.Exception.Message))
    }
    foreach ($strKey in @('HKLM:\SOFTWARE\Wow6432Node\Microsoft\SoftGrid\4.5\Client\AppFS', 'HKLM:\SOFTWARE\Microsoft\SoftGrid\4.5\Client\AppFS')) {
        if (Test-Path -LiteralPath $strKey) {
            $objKey = Get-Item -LiteralPath $strKey
            foreach ($arrPair in @(@('Cache Size Value', 'FileSize'), @('Cache Drive', 'DriveLetter'))) {
                $objItem = & $scriptBlockNewItem 'Cache' $arrPair[0]
                $objItem.Value = [string]$objKey.GetValue($arrPair[1])
                $arrItem += $objItem
            }
            break
        }
    }
    [pscustomobject]@{ Items = $arrItem; Problems = @($listProblem); ProblemDetail = @($listDetail) }
}

# Runs on the device. Changes one application or one package with sftmime.exe. The item must exist in
# the client WMI classes, so no name from the caller reaches the command line unchecked.
$script:scriptBlockAppVAction = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][ValidateSet('Application', 'Package')][string]$Target,
        [Parameter(Mandatory = $true)][ValidateSet('Load', 'Unload', 'Repair', 'Delete')][string]$Operation,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $false)][string]$Version = '',
        [Parameter(Mandatory = $false)][int]$TimeoutSecond = 600
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    # Stops the processes that a process started after this run began, children first. The time test skips a
    # process that has the id of a parent only by reuse.
    $scriptBlockStopChild = {
        param([int]$ParentId, [datetime]$Since)
        foreach ($objChild in @(Get-CimInstance -ClassName 'Win32_Process' -Filter ('ParentProcessId = {0}' -f $ParentId) -ErrorAction SilentlyContinue)) {
            if ($objChild.CreationDate -ge $Since) {
                & $scriptBlockStopChild $objChild.ProcessId $Since
                Stop-Process -Id $objChild.ProcessId -Force -ErrorAction SilentlyContinue
            }
        }
    }
    try {
        # A value that ends in a backslash would turn the closing quote of the argument into a literal quote.
        if ($Name -notmatch '^[^"\x00-\x1F]{1,256}(?<!\\)\z' -or $Version -notmatch '^[^"\x00-\x1F]{0,64}(?<!\\)\z') {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'The name or the version has a character that is not allowed. Nothing ran.'; Steps = @($listStep); Detail = @() }
        }
        if ($Target -eq 'Package' -and $Operation -eq 'Repair') {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'The App-V 4.6 client has no repair for a package. Nothing ran.'; Steps = @($listStep); Detail = @() }
        }
        $strNamespace = 'root\microsoft\appvirt\client'
        try {
            $arrFound = @(Get-CimInstance -Namespace $strNamespace -ClassName $Target -ErrorAction Stop | Where-Object { $_.Name -eq $Name -and ($Target -eq 'Package' -or [string]$_.Version -eq $Version) })
        } catch {
            $listDetail.Add(('Read: {0}' -f $_.Exception.Message))
            return [pscustomobject]@{ Succeeded = $false; Summary = 'The App-V 4.6 client cannot be read on the device. Nothing ran.'; Steps = @($listStep); Detail = @($listDetail) }
        }
        if ($arrFound.Count -eq 0) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('The device has no App-V {0} with this name. Nothing ran.' -f $Target.ToLowerInvariant()); Steps = @($listStep); Detail = @() }
        }
        $listStep.Add(('Found the App-V {0} {1} in the client.' -f $Target.ToLowerInvariant(), $Name))
        $strProgram = ''
        foreach ($strRoot in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
            if ($strRoot) {
                $strCandidate = Join-Path -Path $strRoot -ChildPath 'Microsoft Application Virtualization Client\sftmime.exe'
                if (Test-Path -LiteralPath $strCandidate -PathType Leaf) { $strProgram = $strCandidate; break }
            }
        }
        if (-not $strProgram) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'sftmime.exe of the App-V client is not on the device. Nothing ran.'; Steps = @($listStep); Detail = @() }
        }
        $strItem = $Name
        $strKind = 'PACKAGE'
        if ($Target -eq 'Application') { $strItem = '{0} {1}' -f $Name, $Version; $strKind = 'APP' }
        $strArgument = '{0} {1}:"{2}"' -f $Operation.ToUpperInvariant(), $strKind, $strItem
        if ($Target -eq 'Package' -and $Operation -eq 'Delete') { $strArgument = '{0} /global' -f $strArgument }
        if ($DryRun) {
            $listStep.Add(('Dry run: would start "{0}" {1}.' -f $strProgram, $strArgument))
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the item and the program are on the device. Nothing changed.'; Steps = @($listStep); Detail = @() }
        }
        $objInfo = New-Object -TypeName 'System.Diagnostics.ProcessStartInfo' -ArgumentList $strProgram, $strArgument
        $objInfo.UseShellExecute = $false
        $objInfo.CreateNoWindow = $true
        $dtmStart = (Get-Date).AddSeconds(-1)
        $objProcess = [System.Diagnostics.Process]::Start($objInfo)
        $listStep.Add(('Started sftmime.exe {0}, process {1}.' -f $strArgument, $objProcess.Id))
        if (-not $objProcess.WaitForExit($TimeoutSecond * 1000)) {
            & $scriptBlockStopChild $objProcess.Id $dtmStart
            $objProcess.Kill()
            return [pscustomobject]@{ Succeeded = $false; Summary = ('sftmime.exe did not end within {0} seconds. The process and the processes that it started were stopped.' -f $TimeoutSecond); Steps = @($listStep); Detail = @() }
        }
        $intExit = $objProcess.ExitCode
        $listStep.Add(('sftmime.exe ended with exit code {0}.' -f $intExit))
        if ($intExit -ne 0) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('sftmime.exe failed with exit code {0}.' -f $intExit); Steps = @($listStep); Detail = @() }
        }
        [pscustomobject]@{ Succeeded = $true; Summary = ('{0} of the App-V {1} {2} ended with exit code 0.' -f $Operation, $Target.ToLowerInvariant(), $Name); Steps = @($listStep); Detail = @() }
    } catch {
        $listDetail.Add([string]$_.Exception.Message)
        [pscustomobject]@{ Succeeded = $false; Summary = 'The App-V action failed. The action log has the reason.'; Steps = @($listStep); Detail = @($listDetail) }
    }
}

#endregion Remote script blocks

#region Public functions

function Get-DeviceInspectorAppV {
    # .SYNOPSIS
    # Reads the App-V 4.6 applications, packages and cache setting of a device.
    #
    # .DESCRIPTION
    # Reads the WMI namespace root\microsoft\appvirt\client on the device and the cache
    # setting in the registry. A device without the App-V client gives no items and one
    # problem text. Each item has a Kind: Application, Package or Cache.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Get-DeviceInspectorAppV -ComputerName 'WS01'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items, Problems, ProblemDetail.
    #
    # .NOTES
    # Non-throwing contract: a connection failure gives a text in Problems.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261222.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockAppVRead }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        Invoke-ActionDeviceRead @hashtableRead
    }
}

function Invoke-DeviceInspectorAppVAction {
    # .SYNOPSIS
    # Loads, unloads, repairs or deletes an App-V 4.6 application or package on a device.
    #
    # .DESCRIPTION
    # The device runs sftmime.exe of its App-V client. The device must list the item in
    # its client WMI classes first, so no other name reaches the command line. An
    # application is named with its name and version. A package has no repair.
    # Delete removes the item from the cache of the device. The window asks for a
    # confirmation that names the device before it runs a change.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Target
    # Application or Package.
    #
    # .PARAMETER Operation
    # Load, Unload, Repair or Delete.
    #
    # .PARAMETER Name
    # The name that the client lists.
    #
    # .PARAMETER Version
    # The version that the client lists. An application needs it.
    #
    # .PARAMETER DryRun
    # Check the item and the program and list the command only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Application -Operation Load -Name 'Viewer' -Version '1.0' -DryRun
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261222.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $true)][ValidateSet('Application', 'Package')][string]$Target,
        [Parameter(Mandatory = $true)][ValidateSet('Load', 'Unload', 'Repair', 'Delete')][string]$Operation,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$Name,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$Version = '',
        [Parameter(Mandatory = $false)][switch]$DryRun,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = ('App-V {0} {1}' -f $Operation.ToLowerInvariant(), $Target.ToLowerInvariant())
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockAppVAction
            ArgumentList = @($Target, $Operation, $Name, $Version)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

#endregion Public functions
