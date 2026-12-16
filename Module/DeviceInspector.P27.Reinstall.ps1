Set-StrictMode -Version Latest

# The client reinstall choices of Options: check the text, and build the ccmsetup.exe command line. Dot-sourced
# after DeviceInspector.P20.ClientSetup.ps1.
#
# An empty value or an unchecked box keeps what the device already uses. All ccmsetup switches come before the
# client.msi properties. A registration token, a password or another secret is refused, never stored or sent.

# Runs here and on the device (its text is sent with the setup block), so it uses nothing from outside.
# $Device is the object of Get-DeviceInspectorClientSetupDefault, or $null. $Choice keys: ManagementPoint,
# SiteCode, UsePkiCert, NoCrlCheck, Source, Switch, Property.
$script:scriptBlockP27SetupArgument = {
    param ($Device, [hashtable]$Choice)

    $strPoint = [string]$Choice['ManagementPoint']
    if (-not $strPoint -and $null -ne $Device) { $strPoint = [string]$Device.ManagementPoint }
    $strSite = [string]$Choice['SiteCode']
    if (-not $strSite -and $null -ne $Device) { $strSite = [string]$Device.SiteCode }

    $listSwitch = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listProperty = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $arrFurtherSwitch = @($Choice['Switch'] | Where-Object { $_ })
    $arrFurtherProperty = @($Choice['Property'] | Where-Object { $_ })
    # A further switch or property replaces the value of the same name.
    $arrSwitchName = @($arrFurtherSwitch | ForEach-Object { (($_ -split ':', 2)[0]).ToLowerInvariant() })
    $arrPropertyName = @($arrFurtherProperty | ForEach-Object { (($_ -split '=', 2)[0]).ToUpperInvariant() })

    if ($Choice['Source']) { $listSwitch.Add(('/source:"{0}"' -f $Choice['Source'])) }
    if ($strPoint) { $listSwitch.Add(('/mp:{0}' -f $strPoint)) }
    if ($Choice['UsePkiCert'] -or ($null -ne $Device -and $Device.UsePkiCert)) { $listSwitch.Add('/UsePKICert') }
    if ($Choice['NoCrlCheck'] -or ($null -ne $Device -and $Device.PSObject.Properties['NoCrlCheck'] -and $Device.NoCrlCheck)) { $listSwitch.Add('/NoCRLCheck') }
    if ($null -ne $Device -and ($Device.ClientService -or $Device.ClientVersion)) { $listSwitch.Add('/forceinstall') }

    if ($strSite -notmatch '^[A-Za-z0-9]{3}\z') { $strSite = 'AUTO' }
    $listProperty.Add(('SMSSITECODE={0}' -f $strSite))
    if ($null -ne $Device -and $null -ne $Device.Property) {
        foreach ($strName in @($Device.Property.Keys)) {
            if ($strName -eq 'SMSSITECODE') { continue }
            $strValue = [string]$Device.Property[$strName]
            if ($strValue -match '\s|;|\|') { $strValue = '"{0}"' -f $strValue }
            $listProperty.Add(('{0}={1}' -f $strName, $strValue))
        }
    }
    if ($null -ne $Device -and $Device.CacheSizeMB -gt 0) { $listProperty.Add(('SMSCACHESIZE={0}' -f $Device.CacheSizeMB)) }

    $arrSwitch = @($listSwitch | Where-Object { $arrSwitchName -notcontains (($_ -split ':', 2)[0]).ToLowerInvariant() }) + $arrFurtherSwitch
    $arrProperty = @($listProperty | Where-Object { $arrPropertyName -notcontains (($_ -split '=', 2)[0]).ToUpperInvariant() }) + $arrFurtherProperty
    (@($arrSwitch) + @($arrProperty)) -join ' '
}

function Test-DeviceInspectorClientSetupText {
    # .SYNOPSIS
    # Checks the further ccmsetup switches and client.msi properties, and splits them.
    #
    # .DESCRIPTION
    # Changes nothing. Every part is a switch that starts with / or a property NAME=value. Quotes must be in
    # pairs. Control characters, /uninstall, and a registration token, password or other secret are refused.
    #
    # .PARAMETER Text
    # The text. Empty is valid.
    #
    # .EXAMPLE
    # Test-DeviceInspectorClientSetupText -Text '/skipprereq:silverlight.exe FSP=fsp01.contoso.com'
    #
    # # Valid, one switch and one property.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Valid, Message, Switch, Property.
    #
    # .NOTES
    # Positional parameters: none.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    $listSwitch = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listProperty = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strMessage = ''
    if ($Text.Length -gt 2000 -or $Text -match '[\x00-\x1F]') {
        $strMessage = 'Further switches and properties: enter one line with no more than 2000 characters.'
    } elseif ($Text -match '(?i)regtoken|password|passwd|pwd=|secret|apikey') {
        $strMessage = 'Further switches and properties: do not enter a token, a password or another secret.'
    } elseif (([regex]::Matches($Text, '"').Count % 2) -ne 0) {
        $strMessage = 'Further switches and properties: a quotation mark has no partner.'
    } else {
        foreach ($objMatch in [regex]::Matches($Text, '(?:[^\s"]|"[^"]*")+')) {
            $strPart = $objMatch.Value
            if ($strPart -match '^(?i)/uninstall\b') { $strMessage = 'Further switches and properties: /uninstall is not allowed for an installation.'; break }
            if ($strPart -match '^/[A-Za-z]+(:.*)?\z') { $listSwitch.Add($strPart); continue }
            if ($strPart -match '^[A-Za-z_][A-Za-z0-9_]*=.+\z') { $listProperty.Add($strPart); continue }
            $strMessage = 'Further switches and properties: each part is a switch that starts with / or a property NAME=value.'
            break
        }
    }
    [pscustomobject]@{
        Valid    = -not $strMessage
        Message  = $strMessage
        Switch   = if ($strMessage) { @() } else { $listSwitch.ToArray() }
        Property = if ($strMessage) { @() } else { $listProperty.ToArray() }
    }
}

# The choice table of the command builder, from the parameters of an installation. Throws for a wrong text.
function New-DeviceInspectorClientSetupChoice {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds a table in memory.')]
    param (
        [string]$ManagementPoint = '', [string]$SiteCode = '', [bool]$UsePkiCert, [bool]$NoCrlCheck,
        [string]$Source = '', [string]$SetupArgument = ''
    )

    $objText = Test-DeviceInspectorClientSetupText -Text $SetupArgument
    if (-not $objText.Valid) { throw $objText.Message }
    @{
        ManagementPoint = $ManagementPoint; SiteCode = $SiteCode; UsePkiCert = $UsePkiCert; NoCrlCheck = $NoCrlCheck
        Source = $Source; Switch = [string[]]@($objText.Switch); Property = [string[]]@($objText.Property)
    }
}

function Get-DeviceInspectorClientInstallCommand {
    # .SYNOPSIS
    # Returns the ccmsetup.exe command line that an installation uses on a device.
    #
    # .DESCRIPTION
    # Changes nothing. Show it in the confirmation. The values of the device fill what the parameters leave empty.
    #
    # .PARAMETER Device
    # The object of Get-DeviceInspectorClientSetupDefault.
    #
    # .PARAMETER ManagementPoint
    # Optional. Replaces the management point of the device.
    #
    # .PARAMETER SiteCode
    # Optional. Replaces the site code of the device.
    #
    # .PARAMETER UsePkiCert
    # Add /UsePKICert.
    #
    # .PARAMETER NoCrlCheck
    # Add /NoCRLCheck.
    #
    # .PARAMETER Source
    # Optional. The /source folder.
    #
    # .PARAMETER SetupArgument
    # Optional. Further switches and properties.
    #
    # .EXAMPLE
    # Get-DeviceInspectorClientInstallCommand -Device (Get-DeviceInspectorClientSetupDefault -ComputerName 'WS01')
    #
    # # The command line for WS01.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string]
    #
    # .NOTES
    # Positional parameters: none.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][AllowNull()][object]$Device,
        [ValidatePattern('^[A-Za-z0-9.-]{0,255}\z')][string]$ManagementPoint = '',
        [ValidatePattern('^([A-Za-z0-9]{3})?\z')][string]$SiteCode = '',
        [switch]$UsePkiCert,
        [switch]$NoCrlCheck,
        [ValidatePattern('^[^"\x00-\x1F]{0,260}\z')][string]$Source = '',
        [string]$SetupArgument = ''
    )

    $hashtableChoice = New-DeviceInspectorClientSetupChoice -ManagementPoint $ManagementPoint -SiteCode $SiteCode `
        -UsePkiCert $UsePkiCert.IsPresent -NoCrlCheck $NoCrlCheck.IsPresent -Source $Source -SetupArgument $SetupArgument
    'ccmsetup.exe {0}' -f (& $script:scriptBlockP27SetupArgument $Device $hashtableChoice)
}

function Get-DeviceInspectorClientReinstallParameter {
    # .SYNOPSIS
    # Returns the client reinstall choices of the settings as parameters of an installation.
    #
    # .DESCRIPTION
    # Only the values that are set. Splat them on Invoke-DeviceInspectorClientInstall or
    # Get-DeviceInspectorClientInstallCommand. A management point or site code that the person enters for one run
    # replaces the saved one.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .EXAMPLE
    # $hashtableChoice = Get-DeviceInspectorClientReinstallParameter -Settings $hashtablePrefs
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [hashtable]
    #
    # .NOTES
    # Positional parameters: none.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory = $true)][hashtable]$Settings
    )

    $hashtableResult = @{}
    foreach ($objPair in @(
            @('ReinstallManagementPoint', 'ManagementPoint'), @('ReinstallSiteCode', 'SiteCode'),
            @('ReinstallSource', 'Source'), @('ReinstallArgument', 'SetupArgument'))) {
        if ($Settings[$objPair[0]]) { $hashtableResult[$objPair[1]] = [string]$Settings[$objPair[0]] }
    }
    if ($Settings['ReinstallUsePkiCert']) { $hashtableResult['UsePkiCert'] = $true }
    if ($Settings['ReinstallNoCrlCheck']) { $hashtableResult['NoCrlCheck'] = $true }
    $hashtableResult
}
