Set-StrictMode -Version Latest

# Read-only WMI browser for one device. The module dot-sources this file, so its functions
# belong to DeviceInspectorCommon and use its helpers. The script blocks named
# scriptBlockRead* only read the device; a test parses them and rejects every call that
# changes state.
#
# A namespace and a class name are parameters of the CIM cmdlets, never text of a query,
# and are checked against a pattern. An instance is found again by a comparison of its
# key values, so no WQL text is built from data of the device or of the caller.
#
# Secret values are replaced on the device, so they do not cross the connection.
#
# A read of a class of the Windows Installer WMI provider (MSIProv), such as
# Win32_Product, makes Windows Installer check and repair the installed products. That
# changes the device, so these classes are not read.

$script:strWmiNamespacePattern = '^root(\\[A-Za-z0-9_]{1,128}){0,10}\z'
$script:strWmiClassPattern = '^[A-Za-z_][A-Za-z0-9_]{0,255}\z'
# Refused before the connection. The device refuses the other classes of the provider.
$script:arrWmiRepairClass = @('Win32_Product', 'CIM_Product')
$script:strWmiRepairText = '{0} is not read: a read of it makes Windows Installer check and repair the installed MSI products. Read the installed applications from the Uninstall registry keys (HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall, and the same below WOW6432Node).'

#region Remote script blocks that read

# Runs on the device. Returns one object for each instance with the property data in
# parallel arrays, because a remote result keeps only one level of objects. With
# KeyName, only the instance with these key values is returned, read again by itself so
# that its lazy properties are filled.
$script:scriptBlockReadWmiInstance = {
    param (
        [Parameter(Mandatory = $true)][string]$Namespace,
        [Parameter(Mandatory = $true)][string]$ClassName,
        [Parameter(Mandatory = $true)][int]$Maximum,
        [string[]]$KeyName,
        [string[]]$KeyText
    )

    $ErrorActionPreference = 'Stop'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $strSecretName = '(?i)(password|passwd|pwd|secret|privatekey|networkaccessusername)'
    $strHidden = '(hidden)'

    $scriptBlockScalar = {
        param($objValue)
        if ($null -eq $objValue) { return $null }
        if ($objValue -is [datetime]) {
            $datetimeValue = $objValue.ToUniversalTime()
            # A root\ccm\ClientSDK date is the local clock time of the device with +000 (see Get-DeviceFact).
            if ($Namespace -eq 'root\ccm\ClientSDK') {
                $datetimeValue = [datetime]::SpecifyKind($datetimeValue, [System.DateTimeKind]::Local).ToUniversalTime()
            }
            return $datetimeValue.ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
        }
        if ($objValue -is [timespan]) { return $objValue.ToString() }
        if ($objValue -is [char]) { return [string]$objValue }
        if ($objValue -is [string]) {
            if ($objValue -match '<PolicySecret') { return $strHidden }
            return $objValue
        }
        return $objValue
    }

    # Text of an embedded instance, three levels at most.
    $scriptBlockValue = {
        param($objValue, [int]$intDepth)
        if ($objValue -is [Microsoft.Management.Infrastructure.CimInstance]) {
            if ($intDepth -ge 3) { return $objValue.CimSystemProperties.ClassName }
            $listPart = foreach ($objProperty in $objValue.CimInstanceProperties) {
                $objInner = $objProperty.Value
                if ($objProperty.Name -match $strSecretName -and $null -ne $objInner) {
                    $objInner = $strHidden
                }
                if ($null -ne $objInner) {
                    '{0}={1}' -f $objProperty.Name, (@(foreach ($objOne in @($objInner)) { & $scriptBlockValue $objOne ($intDepth + 1) }) -join ', ')
                }
            }
            return '{0} {{{1}}}' -f $objValue.CimSystemProperties.ClassName, (@($listPart) -join '; ')
        }
        return (& $scriptBlockScalar $objValue)
    }

    # The text of a key value as it stands in a WMI object path.
    $scriptBlockKey = {
        param($objValue)
        if ($objValue -is [datetime]) {
            $intOffset = [int][System.TimeZoneInfo]::Local.GetUtcOffset($objValue).TotalMinutes
            $strSign = '+'
            if ($intOffset -lt 0) { $strSign = '-' }
            return '{0}{1}{2:000}' -f $objValue.ToString('yyyyMMddHHmmss.ffffff', $objCulture), $strSign, [Math]::Abs($intOffset)
        }
        if ($objValue -is [bool]) {
            if ($objValue) { return 'TRUE' }
            return 'FALSE'
        }
        return [string]::Format($objCulture, '{0}', $objValue)
    }

    $scriptBlockRow = {
        param($objInstance)
        $listName = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listType = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listValue = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $listKeyName = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listKeyText = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listKeyType = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $arrProperty = @($objInstance.CimInstanceProperties)
        $boolSecretItem = $false
        foreach ($objProperty in $arrProperty) {
            if (@('Name', 'VariableName') -contains $objProperty.Name -and [string]$objProperty.Value -match $strSecretName) {
                $boolSecretItem = $true
            }
        }
        foreach ($objProperty in $arrProperty) {
            $strName = $objProperty.Name
            $objValue = $objProperty.Value
            $boolHide = $strName -match $strSecretName
            # A collection variable and a task sequence hold encoded secrets.
            if ($boolSecretItem -and @('Value', 'VariableValue') -contains $strName) { $boolHide = $true }
            if ($ClassName -eq 'CCM_CollectionVariable' -and $strName -eq 'Value') { $boolHide = $true }
            if ($strName -eq 'TS_Sequence') { $boolHide = $true }
            $boolKey = ($objProperty.Flags -band [Microsoft.Management.Infrastructure.CimFlags]::Key) -ne 0
            # A yes or no value, such as PasswordRequired, is not a secret.
            if ($objValue -is [bool]) { $boolHide = $false }
            if ($boolHide -and $null -ne $objValue) {
                $objShown = $strHidden
            } elseif ($null -eq $objValue) {
                $objShown = $null
            } elseif ($objValue -is [array]) {
                $objShown = @(foreach ($objOne in $objValue) { & $scriptBlockValue $objOne 0 }) -join '; '
            } else {
                $objShown = & $scriptBlockValue $objValue 0
            }
            $listName.Add($strName)
            $listType.Add([string]$objProperty.CimType)
            $listValue.Add($objShown)
            if ($boolKey) {
                $listKeyName.Add($strName)
                $listKeyType.Add([string]$objProperty.CimType)
                if ($boolHide) {
                    $listKeyText.Add($strHidden)
                } else {
                    $listKeyText.Add([string](& $scriptBlockKey $objValue))
                }
            }
        }
        [pscustomobject]@{
            ServerName = [string]$env:COMPUTERNAME
            Names      = [string[]]$listName.ToArray()
            Types      = [string[]]$listType.ToArray()
            Values     = [object[]]$listValue.ToArray()
            KeyNames   = [string[]]$listKeyName.ToArray()
            KeyTexts   = [string[]]$listKeyText.ToArray()
            KeyTypes   = [string[]]$listKeyType.ToArray()
        }
    }

    # A read of a class also reads its subclasses, so a class above a class of the
    # Windows Installer provider is refused too. The provider exists in root\cimv2 only.
    if ($Namespace -eq 'root\cimv2') {
        foreach ($objClass in @(Get-CimClass -Namespace $Namespace -OperationTimeoutSec 120)) {
            $objQualifier = $objClass.CimClassQualifiers['provider']
            if ($null -eq $objQualifier -or [string]$objQualifier.Value -ne 'MSIProv') { continue }
            for ($objUp = $objClass; $null -ne $objUp; $objUp = $objUp.CimSuperClass) {
                if ($objUp.CimClassName -eq $ClassName) { throw 'DeviceInspectorRepairClass' }
            }
        }
    }

    $hashtableRead = @{ Namespace = $Namespace; ClassName = $ClassName; OperationTimeoutSec = 120 }
    if ($null -eq $KeyName -or $KeyName.Count -eq 0) {
        # Select-Object stops the read, so a large class is not read to the end.
        Get-CimInstance @hashtableRead | Select-Object -First ($Maximum + 1) | ForEach-Object { & $scriptBlockRow $_ }
        return
    }
    Get-CimInstance @hashtableRead | Where-Object {
        $objCandidate = $_
        $boolSame = $true
        for ($intIndex = 0; $intIndex -lt $KeyName.Count; $intIndex++) {
            $objProperty = $objCandidate.CimInstanceProperties[$KeyName[$intIndex]]
            if ($null -eq $objProperty -or [string](& $scriptBlockKey $objProperty.Value) -cne $KeyText[$intIndex]) {
                $boolSame = $false
                break
            }
        }
        $boolSame
    } | Select-Object -First 1 | ForEach-Object {
        $objFull = $_
        try {
            $objFull = Get-CimInstance -InputObject $_ -OperationTimeoutSec 120
        } catch {
            # A provider without a read of one instance: the values of the list stay.
            $objFull = $_
        }
        & $scriptBlockRow $objFull
    }
}

# Runs on the device. Lists the class names of a namespace.
$script:scriptBlockReadWmiClass = {
    param ([Parameter(Mandatory = $true)][string]$Namespace)

    $ErrorActionPreference = 'Stop'
    Get-CimClass -Namespace $Namespace -OperationTimeoutSec 120 | ForEach-Object { $_.CimClassName } | Sort-Object
}

#endregion Remote script blocks that read

#region Private helpers

function ConvertTo-WmiInstanceRow {
    # .SYNOPSIS
    # Builds one instance row from the output of the device script block.
    #
    # .PARAMETER Raw
    # One object of scriptBlockReadWmiInstance.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Namespace
    # The namespace.
    #
    # .PARAMETER ClassName
    # The class name.
    #
    # .EXAMPLE
    # ConvertTo-WmiInstanceRow -Raw $objRaw -ComputerName 'WS01' -Namespace 'root\ccm' -ClassName 'SMS_Client'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] The row.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [object]$Raw,

        [Parameter(Mandatory = $true)]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [string]$Namespace,

        [Parameter(Mandatory = $true)]
        [string]$ClassName
    )

    process {
        $arrName = @($Raw.Names)
        $arrType = @($Raw.Types)
        $arrValue = @($Raw.Values)
        $arrKeyName = @($Raw.KeyNames)
        $arrKeyText = @($Raw.KeyTexts)
        $arrKeyType = @($Raw.KeyTypes)
        $arrProperty = @(for ($intIndex = 0; $intIndex -lt $arrName.Count; $intIndex++) {
                [pscustomobject]@{
                    Name  = [string]$arrName[$intIndex]
                    Type  = [string]$arrType[$intIndex]
                    Value = $arrValue[$intIndex]
                    IsKey = $arrKeyName -contains $arrName[$intIndex]
                }
            })
        $arrKey = @(for ($intIndex = 0; $intIndex -lt $arrKeyName.Count; $intIndex++) {
                [pscustomobject]@{ Name = [string]$arrKeyName[$intIndex]; Text = [string]$arrKeyText[$intIndex]; Type = [string]$arrKeyType[$intIndex] }
            })
        $arrPart = @(foreach ($objKey in $arrKey) {
                if (@('String', 'DateTime', 'Reference', 'Char16') -contains $objKey.Type) {
                    '{0}="{1}"' -f $objKey.Name, $objKey.Text.Replace('\', '\\').Replace('"', '\"')
                } else {
                    '{0}={1}' -f $objKey.Name, $objKey.Text
                }
            })
        $strRelative = $ClassName
        if ($arrPart.Count -gt 0) {
            $strRelative = '{0}.{1}' -f $ClassName, ($arrPart -join ',')
        } else {
            # A class without a key property has one instance.
            $strRelative = '{0}=@' -f $ClassName
        }
        $strLabel = @($arrKey | ForEach-Object { $_.Text }) -join ', '
        if (-not $strLabel) {
            $strLabel = $ClassName
        }
        $strServer = [string]$Raw.ServerName
        if (-not $strServer) { $strServer = $ComputerName }
        [pscustomobject]@{
            ComputerName = $ComputerName
            Namespace    = $Namespace
            ClassName    = $ClassName
            Label        = $strLabel
            Path         = '\\{0}\{1}:{2}' -f $strServer, $Namespace, $strRelative
            Keys         = [object[]]$arrKey
            Properties   = [object[]]$arrProperty
        }
    }
}

function Invoke-WmiBrowserRead {
    # .SYNOPSIS
    # Runs one read script block of this file on the device.
    #
    # .DESCRIPTION
    # A failure becomes a result with no items and a fixed text in Problems. The
    # exception text goes to ProblemDetail only.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ScriptBlock
    # A read script block of this file.
    #
    # .PARAMETER ArgumentList
    # The arguments of the script block.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-WmiBrowserRead -ComputerName 'WS01' -ScriptBlock $script:scriptBlockReadWmiClass -ArgumentList @('root\ccm')
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Raw, Problems, ProblemDetail.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [scriptblock]$ScriptBlock,

        [Parameter(Mandatory = $true)]
        [object[]]$ArgumentList,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableInvoke = @{
            ComputerName = $ComputerName
            ScriptBlock  = $ScriptBlock
            ArgumentList = $ArgumentList
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableInvoke['Credential'] = $Credential
        }
        $arrRaw = @()
        $arrProblem = @()
        $arrDetail = @()
        try {
            $arrRaw = @(Invoke-ActionDeviceScript @hashtableInvoke | Where-Object { $null -ne $_ })
        } catch {
            $strRaw = [string]$_.Exception.Message
            $arrDetail = @($strRaw)
            if ($strRaw -match 'DeviceInspectorRepairClass') {
                $arrProblem = @($script:strWmiRepairText -f $ArgumentList[1])
            } elseif ($strRaw -match '(?i)invalid namespace') {
                $arrProblem = @('The namespace is not on {0}.' -f $ComputerName)
            } elseif ($strRaw -match '(?i)invalid class') {
                $arrProblem = @('The class is not in this namespace on {0}.' -f $ComputerName)
            } else {
                $arrProblem = @('Cannot read WMI on {0}. The log file has the reason.' -f $ComputerName)
            }
        }
        [pscustomobject]@{
            Raw           = [object[]]$arrRaw
            Problems      = [string[]]$arrProblem
            ProblemDetail = [string[]]$arrDetail
        }
    }
}

#endregion Private helpers

#region Public functions

function Get-DeviceInspectorWmiNamespace {
    # .SYNOPSIS
    # Lists the namespaces that the WMI browser offers.
    #
    # .DESCRIPTION
    # A fixed list. The read functions also accept any other namespace below root.
    #
    # .EXAMPLE
    # Get-DeviceInspectorWmiNamespace
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] One namespace for each object.
    #
    # .NOTES
    # Version: 1.0.20261215.0
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    process {
        'root\cimv2'
        'root\ccm'
        'root\ccm\ClientSDK'
        'root\ccm\CIModels'
        'root\ccm\InvAgt'
        'root\ccm\Policy\Machine\ActualConfig'
        'root\ccm\Policy\Machine\RequestedConfig'
        'root\ccm\Scheduler'
        'root\ccm\SoftMgmtAgent'
        'root\ccm\SoftwareUpdates\UpdatesStore'
        'root\ccm\SoftwareUpdates\DeploymentAgent'
        'root\ccm\StateMsg'
        'root\ccm\dcm'
        'root\cimv2\sms'
        'root\wmi'
    }
}

function Get-DeviceInspectorWmiClass {
    # .SYNOPSIS
    # Lists the class names of a namespace on a device.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Namespace
    # The namespace, root or below.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorWmiClass -ComputerName 'WS01' -Namespace 'root\ccm').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, Namespace, Items (class names), Problems,
    # ProblemDetail.
    #
    # .NOTES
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
        [ValidateScript({ $_ -match $script:strWmiNamespacePattern })]
        [string]$Namespace,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockReadWmiClass; ArgumentList = @($Namespace) }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        $objRead = Invoke-WmiBrowserRead @hashtableRead
        [pscustomobject]@{
            ComputerName  = $ComputerName
            Namespace     = $Namespace
            Items         = [string[]]@($objRead.Raw | ForEach-Object { [string]$_ })
            Problems      = $objRead.Problems
            ProblemDetail = $objRead.ProblemDetail
        }
    }
}

function Get-DeviceInspectorWmiInstance {
    # .SYNOPSIS
    # Lists the instances of a WMI class on a device, with their properties.
    #
    # .DESCRIPTION
    # Read only, over WinRM. At most Maximum instances are returned; Truncated says
    # when the class has more. Each row holds Label (the key values), Path (the WMI
    # object path), Keys and Properties (Name, Type, Value, IsKey). A list value is one
    # text with ; between the parts. A secret value shows as (hidden). Lazy properties
    # are empty here; Get-DeviceInspectorWmiInstanceDetail fills them. A class of the
    # Windows Installer provider, such as Win32_Product, is not read, because a read of
    # it can repair installed products; Problems says so.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Namespace
    # The namespace, root or below.
    #
    # .PARAMETER ClassName
    # The class name.
    #
    # .PARAMETER Maximum
    # The most instances to return. The default is 50.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorWmiInstance -ComputerName 'WS01' -Namespace 'root\ccm' -ClassName 'SMS_Client').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, Namespace, ClassName, ReadAt, Items,
    # Count, Truncated, Problems, ProblemDetail.
    #
    # .NOTES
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
        [ValidateScript({ $_ -match $script:strWmiNamespacePattern })]
        [string]$Namespace,

        [Parameter(Mandatory = $true)]
        [ValidateScript({ $_ -match $script:strWmiClassPattern })]
        [string]$ClassName,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 5000)]
        [int]$Maximum = 50,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockReadWmiInstance
            ArgumentList = @($Namespace, $ClassName, $Maximum)
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        if ($script:arrWmiRepairClass -contains $ClassName) {
            $objRead = [pscustomobject]@{ Raw = [object[]]@(); Problems = [string[]]@($script:strWmiRepairText -f $ClassName); ProblemDetail = [string[]]@() }
        } else {
            $objRead = Invoke-WmiBrowserRead @hashtableRead
        }
        $arrItem = @($objRead.Raw | Select-Object -First $Maximum | ForEach-Object {
                ConvertTo-WmiInstanceRow -Raw $_ -ComputerName $ComputerName -Namespace $Namespace -ClassName $ClassName
            })
        [pscustomobject]@{
            ComputerName  = $ComputerName
            Namespace     = $Namespace
            ClassName     = $ClassName
            ReadAt        = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
            Items         = [object[]]$arrItem
            Count         = $arrItem.Count
            Truncated     = $objRead.Raw.Count -gt $Maximum
            Problems      = $objRead.Problems
            ProblemDetail = $objRead.ProblemDetail
        }
    }
}

function Get-DeviceInspectorWmiInstanceDetail {
    # .SYNOPSIS
    # Reads one instance again, with its lazy properties.
    #
    # .DESCRIPTION
    # Read only. The device enumerates the class, finds the instance with the same key
    # values and reads it by itself. Item is $null when the instance is not there now.
    #
    # .PARAMETER Instance
    # A row from Get-DeviceInspectorWmiInstance.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorWmiInstanceDetail -Instance $objList.Items[0]).Item.Properties
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Item, Problems, ProblemDetail.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [object]$Instance,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $strComputer = [string]$Instance.ComputerName
        $strNamespace = [string]$Instance.Namespace
        $strClass = [string]$Instance.ClassName
        if ($strComputer -notmatch '^[A-Za-z0-9_.-]{1,255}\z' -or $strNamespace -notmatch $script:strWmiNamespacePattern -or $strClass -notmatch $script:strWmiClassPattern) {
            throw 'The instance has no valid device name, namespace or class name.'
        }
        $arrKey = @($Instance.Keys)
        $arrKeyName = [string[]]@($arrKey | ForEach-Object { [string]$_.Name })
        $arrKeyText = [string[]]@($arrKey | ForEach-Object { [string]$_.Text })
        $hashtableRead = @{
            ComputerName = $strComputer
            ScriptBlock  = $script:scriptBlockReadWmiInstance
            ArgumentList = @($strNamespace, $strClass, 1, $arrKeyName, $arrKeyText)
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        if ($script:arrWmiRepairClass -contains $strClass) {
            return [pscustomobject]@{ Item = $null; Problems = [string[]]@($script:strWmiRepairText -f $strClass); ProblemDetail = [string[]]@() }
        }
        $objRead = Invoke-WmiBrowserRead @hashtableRead
        $objItem = $null
        $arrProblem = $objRead.Problems
        if ($objRead.Raw.Count -gt 0) {
            $objItem = ConvertTo-WmiInstanceRow -Raw $objRead.Raw[0] -ComputerName $strComputer -Namespace $strNamespace -ClassName $strClass
        } elseif ($arrProblem.Count -eq 0) {
            $arrProblem = [string[]]@('The instance is not on the device now. Refresh the list.')
        }
        [pscustomobject]@{
            Item          = $objItem
            Problems      = $arrProblem
            ProblemDetail = $objRead.ProblemDetail
        }
    }
}

function Get-DeviceInspectorWmiSnippet {
    # .SYNOPSIS
    # Returns a Get-CimInstance command that reads one instance.
    #
    # .DESCRIPTION
    # Every value is in a single-quoted string with the quote characters doubled, and
    # key values in the filter are escaped for WQL, so a value of the device cannot add
    # a command when the text is run.
    #
    # .PARAMETER Instance
    # A row from Get-DeviceInspectorWmiInstance.
    #
    # .EXAMPLE
    # Get-DeviceInspectorWmiSnippet -Instance $objList.Items[0]
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The command.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [object]$Instance
    )

    process {
        $strComputer = [string]$Instance.ComputerName
        $strNamespace = [string]$Instance.Namespace
        $strClass = [string]$Instance.ClassName
        if ($strComputer -notmatch '^[A-Za-z0-9_.-]{1,255}\z' -or $strNamespace -notmatch $script:strWmiNamespacePattern -or $strClass -notmatch $script:strWmiClassPattern) {
            throw 'The instance has no valid device name, namespace or class name.'
        }
        $arrPart = @(foreach ($objKey in @($Instance.Keys)) {
                $strName = [string]$objKey.Name
                $strText = [string]$objKey.Text
                if ($strName -notmatch $script:strWmiClassPattern) {
                    throw 'A key has no valid name.'
                }
                if (@('String', 'DateTime', 'Reference', 'Char16') -contains $objKey.Type) {
                    '{0} = "{1}"' -f $strName, $strText.Replace('\', '\\').Replace('"', '\"')
                } elseif ($strText -match '^(TRUE|FALSE|-?\d{1,20})\z') {
                    '{0} = {1}' -f $strName, $strText
                } else {
                    throw 'A key value does not fit its type.'
                }
            })
        $strCommand = "Get-CimInstance -ComputerName '{0}' -Namespace '{1}' -ClassName '{2}'" -f $strComputer, $strNamespace, $strClass
        if ($arrPart.Count -gt 0) {
            $strFilter = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent(($arrPart -join ' AND '))
            $strCommand = "{0} -Filter '{1}'" -f $strCommand, $strFilter
        }
        return $strCommand
    }
}

function ConvertTo-DeviceInspectorWmiJson {
    # .SYNOPSIS
    # Returns instance rows as JSON text, for the clipboard.
    #
    # .PARAMETER Instance
    # One row or more from Get-DeviceInspectorWmiInstance.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorWmiJson -Instance $objList.Items[0]
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] A JSON object for one row, a JSON array for more.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [object[]]$Instance
    )

    process {
        $arrRow = @(foreach ($objInstance in $Instance) {
                $orderedRow = [ordered]@{}
                foreach ($objProperty in $objInstance.Properties) {
                    $orderedRow[$objProperty.Name] = $objProperty.Value
                }
                [pscustomobject]$orderedRow
            })
        if ($arrRow.Count -eq 1) {
            return ConvertTo-Json -InputObject $arrRow[0]
        }
        ConvertTo-Json -InputObject $arrRow
    }
}

#endregion Public functions
