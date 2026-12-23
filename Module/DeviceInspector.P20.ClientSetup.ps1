Set-StrictMode -Version Latest

# Client installation and removal: remove the client (Z-257), install or reinstall it
# with a management point and a site code (Z-258, Z-261), show and run an edited install
# script (Z-259), and the values that the install dialog starts with (Z-260). Dot-sourced
# after DeviceInspectorActions.ps1 and DeviceInspector.P20.Guard.ps1.
#
# A reinstall keeps the settings of the last installation. Only the named parameters and
# properties are copied, so a registration token or another secret of an old command line
# is never passed on, shown or logged.

#region Remote script blocks

# Read only. The settings that a new installation keeps.
$script:scriptBlockP20SetupRead = {
    $ErrorActionPreference = 'Stop'
    $hashtableKept = [ordered]@{}
    $boolPki = $false
    $boolNoCrl = $false
    $objSetup = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\CCMSetup' -ErrorAction SilentlyContinue
    $strLastPoint = ''
    if ($null -ne $objSetup) {
        # The first installation line, then the last successful one, which wins.
        foreach ($strValueName in 'InitialCommandLine', 'LastSuccessfulInstallParams') {
            if ($null -eq $objSetup.PSObject.Properties[$strValueName]) { continue }
            $strLine = [string]$objSetup.$strValueName
            if ($strLine -match '(?i)(?:^|[\s"])/UsePKICert(?:[\s"]|$)') { $boolPki = $true }
            if ($strLine -match '(?i)(?:^|[\s"])/NoCRLCheck(?:[\s"]|$)') { $boolNoCrl = $true }
            $strPattern = '(?i)(?<![A-Za-z])(SMSSITECODE|FSP|DNSSUFFIX|CCMHTTPPORT|CCMHTTPSPORT|CCMCERTSEL|CCMCERTSTORE|CCMCERTISSUERS|CCMHOSTNAME|CCMALWAYSINF)=(?:"([^"]*)"|([^\s"]+))'
            foreach ($objMatch in [regex]::Matches($strLine, $strPattern)) {
                $strValue = $objMatch.Groups[2].Value + $objMatch.Groups[3].Value
                if ($strValue) { $hashtableKept[$objMatch.Groups[1].Value.ToUpperInvariant()] = $strValue }
            }
        }
        if ($null -ne $objSetup.PSObject.Properties['LastValidMP']) { $strLastPoint = [string]$objSetup.LastValidMP }
    }
    $strPoint = ''
    $strSite = ''
    $strVersion = ''
    $intCacheSize = 0
    try {
        $strVersion = [string](Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client').ClientVersion
        $strSite = ([string](Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'GetAssignedSite').sSiteCode).Trim()
        $strPoint = [string](@(Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Authority')[0].CurrentManagementPoint)
        $intCacheSize = [int](@(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CacheConfig')[0].Size)
    } catch {
        Write-Debug -Message $_.Exception.Message
    }
    if (-not $strPoint) { $strPoint = $strLastPoint }
    if (-not $strSite -and $hashtableKept.Contains('SMSSITECODE')) { $strSite = $hashtableKept['SMSSITECODE'] }
    [pscustomobject]@{
        ManagementPoint = ($strPoint -replace '^(?i)https?://', '').TrimEnd('/')
        SiteCode        = $strSite
        ClientVersion   = $strVersion
        ClientService   = ($null -ne (Get-Service -Name 'CcmExec' -ErrorAction SilentlyContinue))
        CacheSizeMB     = $intCacheSize
        UsePkiCert      = $boolPki
        NoCrlCheck      = $boolNoCrl
        Property        = $hashtableKept
        SetupRunning    = (@(Get-Process -Name 'ccmsetup' -ErrorAction SilentlyContinue).Count -gt 0)
        SetupFile       = (Test-Path -LiteralPath (Join-Path -Path $env:windir -ChildPath 'ccmsetup\ccmsetup.exe') -PathType Leaf)
    }
}

# Installs, reinstalls or uninstalls with ccmsetup.exe and waits until it ends.
$script:scriptBlockP20Setup = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][ValidateSet('Install', 'Uninstall')][string]$Operation,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$ManagementPoint,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$SiteCode,
        [Parameter(Mandatory = $true)][bool]$ClearCache,
        [Parameter(Mandatory = $true)][int]$TimeoutMinutes,
        [Parameter(Mandatory = $true)][string]$BusyText,
        [Parameter(Mandatory = $true)][string]$ReadText,
        [Parameter(Mandatory = $false)][AllowNull()][hashtable]$Choice = $null,
        [Parameter(Mandatory = $false)][string]$ArgumentText = ''
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockResult = {
        param([bool]$boolSucceeded, [string]$strSummary)
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
    }
    $strLog = Join-Path -Path $env:windir -ChildPath 'ccmsetup\Logs\ccmsetup.log'
    $strEnd = 'CcmSetup is exiting with return code (\d+)|CcmSetup failed with error code (0x[0-9A-Fa-f]+)'
    $strDownloadFolder = ''
    $ProgressPreference = 'SilentlyContinue'
    # An empty text when the file passes, else the reason. The signature must be valid and from Microsoft Corporation,
    # and the file name, product and version must be those of ccmsetup.exe of Configuration Manager (5.x).
    $scriptBlockFileProblem = {
        param([string]$Path)
        if ([System.IO.Path]::GetFileName($Path) -ne 'ccmsetup.exe') { return 'The file name is not ccmsetup.exe.' }
        $objSignature = Get-AuthenticodeSignature -LiteralPath $Path
        if ([string]$objSignature.Status -ne 'Valid') { return ('The signature is {0}.' -f [string]$objSignature.Status) }
        $strSubject = ''
        if ($null -ne $objSignature.SignerCertificate) { $strSubject = [string]$objSignature.SignerCertificate.Subject }
        if ($strSubject -notmatch '(^|,\s*)CN="?Microsoft Corporation"?(,|$)') { return 'The signer is not Microsoft Corporation.' }
        $objInfo = (Get-Item -LiteralPath $Path).VersionInfo
        if ([string]$objInfo.OriginalFilename -ne 'ccmsetup.exe') { return 'The original file name is not ccmsetup.exe.' }
        if ([string]$objInfo.ProductName -notlike '*Configuration Manager*') { return 'The product is not Configuration Manager.' }
        if ([string]$objInfo.FileVersion -notmatch '^5\.\d+\.\d+\.\d+') { return ('The version {0} is not a Configuration Manager 5 version.' -f [string]$objInfo.FileVersion) }
        ''
    }

    try {
        $strBusy = [string](& ([scriptblock]::Create($BusyText)))
        if ($strBusy) {
            return (& $scriptBlockResult $false ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy))
        }
        $objNow = & ([scriptblock]::Create($ReadText))
        if ($objNow.ClientVersion) { $listStep.Add(('Client version {0} is installed, site {1}.' -f $objNow.ClientVersion, $objNow.SiteCode)) } else { $listStep.Add('No client answers on the device.') }
        $strLocal = Join-Path -Path $env:windir -ChildPath 'ccmsetup\ccmsetup.exe'

        if ($Operation -eq 'Uninstall') {
            if (-not (Test-Path -LiteralPath $strLocal -PathType Leaf)) { return (& $scriptBlockResult $false ('{0} is not on the device. Nothing changed.' -f $strLocal)) }
            if (-not $objNow.ClientService -and -not $objNow.ClientVersion) { return (& $scriptBlockResult $true 'No client is installed. Nothing changed.') }
            $strArgument = '/uninstall'
        } else {
            $strPoint = $ManagementPoint
            if (-not $strPoint) { $strPoint = $objNow.ManagementPoint }
            if ($strPoint -notmatch '^[A-Za-z0-9.-]{1,255}\z') { return (& $scriptBlockResult $false 'No management point is known for the device. Enter one. Nothing changed.') }
            if ($null -eq $Choice) { $Choice = @{} }
            $Choice['ManagementPoint'] = $strPoint
            $Choice['SiteCode'] = $SiteCode
            $strArgument = [string](& ([scriptblock]::Create($ArgumentText)) $objNow $Choice)
        }
        $listStep.Add(('Command: ccmsetup.exe {0}' -f $strArgument))

        $arrCache = @()
        $objResource = $null
        if ($ClearCache) {
            # The client's own cache object, never a forced delete. Items that persist or are in use stay.
            $objResource = New-Object -ComObject 'UIResource.UIResourceMgr'
            $arrCache = @($objResource.GetCacheInfo().GetCacheElements())
            $listStep.Add(('Cache items: {0}.' -f $arrCache.Count))
        }
        if ($DryRun) {
            if ($ClearCache) { $listStep.Add('Dry run: would delete the cache items that do not persist and are not in use.') }
            $listStep.Add(('Dry run: would run client setup and wait up to {0} minutes.' -f $TimeoutMinutes))
            return (& $scriptBlockResult $true 'Dry run: the device answers. Nothing changed.')
        }

        $strFile = $strLocal
        if ($Operation -eq 'Install') {
            $strDownloadFolder = Join-Path -Path $env:windir -ChildPath ('Temp\DeviceInspector-ccmsetup-{0}' -f [guid]::NewGuid().ToString('N'))
            $null = New-Item -Path $strDownloadFolder -ItemType Directory
            $strDownload = Join-Path -Path $strDownloadFolder -ChildPath 'ccmsetup.exe'
            # HTTPS first, where the management point offers it. HTTP only when HTTPS fails. Either way the file
            # must pass the check below before it runs. The download has a time limit and follows no redirect.
            try {
                [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
            } catch {
                Write-Debug -Message $_.Exception.Message
            }
            foreach ($strScheme in 'https', 'http') {
                try {
                    Invoke-WebRequest -Uri ('{0}://{1}/CCM_Client/ccmsetup.exe' -f $strScheme, $strPoint) -OutFile $strDownload -UseBasicParsing -TimeoutSec 120 -MaximumRedirection 0
                    $strFile = $strDownload
                    $listStep.Add(('Downloaded ccmsetup.exe from {0} over {1}.' -f $strPoint, $strScheme))
                    break
                } catch {
                    $listDetail.Add(('Download from {0} over {1}: {2}' -f $strPoint, $strScheme, $_.Exception.Message))
                    if (Test-Path -LiteralPath $strDownload) { Remove-Item -LiteralPath $strDownload -Force -ErrorAction SilentlyContinue }
                }
            }
            if ($strFile -ne $strDownload) {
                $listStep.Add('The download of ccmsetup.exe from the management point failed. The copy on the device is used.')
            }
        }
        if (-not (Test-Path -LiteralPath $strFile -PathType Leaf)) { return (& $scriptBlockResult $false 'No ccmsetup.exe is available. Nothing changed.') }
        # The file runs as SYSTEM. It must be ccmsetup.exe of Configuration Manager with a valid signature of Microsoft Corporation.
        $strProblem = [string](& $scriptBlockFileProblem $strFile)
        if ($strProblem) {
            $listDetail.Add($strProblem)
            return (& $scriptBlockResult $false ('ccmsetup.exe is not the Configuration Manager setup of Microsoft. Nothing ran. {0}' -f $strProblem))
        }

        if ($ClearCache) {
            $intDeleted = 0
            foreach ($objElement in $arrCache) {
                try {
                    if ([int]$objElement.ReferenceCount -gt 0) { continue }
                    $objResource.GetCacheInfo().DeleteCacheElement([string]$objElement.CacheElementId)
                    $intDeleted++
                } catch {
                    $listDetail.Add(('Cache item {0}: {1}' -f $objElement.CacheElementId, $_.Exception.Message))
                }
            }
            $listStep.Add(('Asked the client to delete {0} cache items.' -f $intDeleted))
        }

        # The last end line before this run. Its time stamp makes it unique.
        $strBefore = ''
        if (Test-Path -LiteralPath $strLog) {
            $arrLine = @(Select-String -LiteralPath $strLog -Pattern $strEnd)
            if ($arrLine.Count -gt 0) { $strBefore = $arrLine[-1].Line }
        }
        $dtmStart = Get-Date
        $null = Start-Process -FilePath $strFile -ArgumentList $strArgument -PassThru
        # ccmsetup starts its own service and ends. Wait until no ccmsetup process runs for 30 seconds.
        $intQuiet = 0
        while (((Get-Date) - $dtmStart).TotalMinutes -lt $TimeoutMinutes -and $intQuiet -lt 3) {
            Start-Sleep -Seconds 10
            if (@(Get-Process -Name 'ccmsetup' -ErrorAction SilentlyContinue).Count -gt 0) { $intQuiet = 0 } else { $intQuiet++ }
        }
        if ($intQuiet -lt 3) {
            $strDownloadFolder = ''
            return (& $scriptBlockResult $false ('Client setup did not end in {0} minutes. It continues on the device. Read ccmsetup.log.' -f $TimeoutMinutes))
        }
        $strCode = 'unknown'
        if (Test-Path -LiteralPath $strLog) {
            $arrLine = @(Select-String -LiteralPath $strLog -Pattern $strEnd)
            if ($arrLine.Count -gt 0 -and $arrLine[-1].Line -cne $strBefore) {
                $objMatch = $arrLine[-1].Matches[0]
                $strCode = $objMatch.Groups[1].Value + $objMatch.Groups[2].Value
            }
        }
        $listStep.Add(('Client setup ended with return code {0}.' -f $strCode))

        if ($Operation -eq 'Uninstall') {
            if (@('0', '7') -notcontains $strCode -or $null -ne (Get-Service -Name 'CcmExec' -ErrorAction SilentlyContinue)) {
                return (& $scriptBlockResult $false 'The client is not removed. Read ccmsetup.log.')
            }
            return (& $scriptBlockResult $true 'The client is removed.')
        }
        if (@('0', '7') -notcontains $strCode) {
            Start-Service -Name 'CcmExec' -ErrorAction SilentlyContinue
            return (& $scriptBlockResult $false ('Client setup ended with return code {0}. Read ccmsetup.log.' -f $strCode))
        }
        $strVersion = ''
        for ($intTry = 0; $intTry -lt 60 -and -not $strVersion; $intTry++) {
            try {
                if ((Get-Service -Name 'CcmExec').Status -eq 'Running') { $strVersion = [string](Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client').ClientVersion }
            } catch {
                $strVersion = ''
            }
            if (-not $strVersion) { Start-Sleep -Seconds 5 }
        }
        if ($strCode -eq '7') {
            return (& $scriptBlockResult $true 'Client setup ended with return code 7. Restart the device to finish the installation. The tool never restarts the device for this.')
        }
        if (-not $strVersion) { return (& $scriptBlockResult $false 'Client setup ended with return code 0, but the client does not answer yet. Check again.') }
        return (& $scriptBlockResult $true ('The client is installed and answers, version {0}.' -f $strVersion))
    } catch {
        $listDetail.Add(('Client setup: {0}' -f $_.Exception.Message))
        & $scriptBlockResult $false 'Client setup failed. The action log has the reason.'
    } finally {
        if ($strDownloadFolder -and (Test-Path -LiteralPath $strDownloadFolder)) {
            Remove-Item -LiteralPath $strDownloadFolder -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# Runs an edited install script. The text is never written to the steps or the log.
$script:scriptBlockP20SetupScript = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$ScriptText,
        [Parameter(Mandatory = $true)][string]$BusyText
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        $strBusy = [string](& ([scriptblock]::Create($BusyText)))
        if ($strBusy) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy); Steps = @($listStep) }
        }
        $arrToken = $null
        $arrError = $null
        $null = [System.Management.Automation.Language.Parser]::ParseInput($ScriptText, [ref]$arrToken, [ref]$arrError)
        if (@($arrError).Count -gt 0) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('The script has a syntax error in line {0}. Nothing ran.' -f $arrError[0].Extent.StartLineNumber); Steps = @($listStep) }
        }
        $listStep.Add(('The script has {0} lines and no syntax error.' -f @($ScriptText -split "`n").Count))
        if ($DryRun) {
            $listStep.Add('Dry run: would run the script on the device.')
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the device answers. Nothing changed.'; Steps = @($listStep) }
        }
        $arrOutput = @(& ([scriptblock]::Create($ScriptText)))
        $listStep.Add(('The script returned {0} objects.' -f $arrOutput.Count))
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The script stopped with an error. The tool does not log the error text of an edited script, because it can hold a secret. Read ccmsetup.log.'; Steps = @($listStep) }
    }
    [pscustomobject]@{ Succeeded = $true; Summary = 'The script ran. Check the client and ccmsetup.log for the result.'; Steps = @($listStep) }
}

#endregion Remote script blocks

function Get-DeviceInspectorClientSetupDefault {
    # .SYNOPSIS
    # Reads the values that a client installation on a device keeps.
    #
    # .DESCRIPTION
    # Changes nothing. The install dialog starts with the management point and the site
    # code of the device.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Get-DeviceInspectorClientSetupDefault -ComputerName 'WS01'
    #
    # # ManagementPoint and SiteCode of WS01.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ManagementPoint, SiteCode, ClientVersion, ClientService, CacheSizeMB,
    # UsePkiCert, NoCrlCheck, Property, SetupRunning, SetupFile.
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

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableInvoke = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockP20SetupRead }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableInvoke['Credential'] = $Credential
        }
        @(Invoke-ActionDeviceScript @hashtableInvoke) | Select-Object -Last 1
    }
}

function Invoke-DeviceInspectorClientInstall {
    # .SYNOPSIS
    # Installs or reinstalls the Configuration Manager client on a device.
    #
    # .DESCRIPTION
    # Downloads ccmsetup.exe from the management point, checks its Microsoft signature and
    # runs it. An installed client is reinstalled with /forceinstall. The site code, FSP,
    # DNS suffix, ports, certificate settings and cache size of the device are kept, unless
    # a parameter replaces them. All ccmsetup switches come before the client.msi properties.
    # Refused during a task sequence, client setup or installation.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ManagementPoint
    # Optional. The management point FQDN. Default: the one the device uses.
    #
    # .PARAMETER SiteCode
    # Optional. Default: the assigned site of the device.
    #
    # .PARAMETER UsePkiCert
    # Add /UsePKICert, also when the device does not use it.
    #
    # .PARAMETER NoCrlCheck
    # Add /NoCRLCheck, also when the device does not use it.
    #
    # .PARAMETER Source
    # Optional. The /source folder, as the device sees it.
    #
    # .PARAMETER SetupArgument
    # Optional. Further ccmsetup switches and client.msi properties. Test-DeviceInspectorClientSetupText
    # gives the rules.
    #
    # .PARAMETER ClearCache
    # Delete the cache items that do not persist and are not in use before setup.
    #
    # .PARAMETER TimeoutMinutes
    # How long to wait for client setup.
    #
    # .PARAMETER DryRun
    # Read the state and list the command only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorClientInstall -ComputerName 'WS01' -DryRun
    #
    # # Lists the ccmsetup command line for WS01. Nothing changes.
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
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[A-Za-z0-9.-]{0,255}\z')]
        [string]$ManagementPoint = '',

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^([A-Za-z0-9]{3})?\z')]
        [string]$SiteCode = '',

        [Parameter(Mandatory = $false)]
        [switch]$UsePkiCert,

        [Parameter(Mandatory = $false)]
        [switch]$NoCrlCheck,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[^"\x00-\x1F]{0,260}\z')]
        [string]$Source = '',

        [Parameter(Mandatory = $false)]
        [string]$SetupArgument = '',

        [Parameter(Mandatory = $false)]
        [switch]$ClearCache,

        [Parameter(Mandatory = $false)]
        [ValidateRange(5, 180)]
        [int]$TimeoutMinutes = 45,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableChoice = New-DeviceInspectorClientSetupChoice -UsePkiCert $UsePkiCert.IsPresent -NoCrlCheck $NoCrlCheck.IsPresent `
            -Source $Source -SetupArgument $SetupArgument
        $hashtableAction = @{
            Action       = 'Install the client'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockP20Setup
            ArgumentList = @('Install', $ManagementPoint, $SiteCode, $ClearCache.IsPresent, $TimeoutMinutes, $script:scriptBlockP20Busy.ToString(), $script:scriptBlockP20SetupRead.ToString(), $hashtableChoice, $script:scriptBlockP27SetupArgument.ToString())
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Invoke-DeviceInspectorClientUninstall {
    # .SYNOPSIS
    # Removes the Configuration Manager client from a device with ccmsetup.exe /uninstall.
    #
    # .DESCRIPTION
    # Waits for client setup to end and checks that the client service is gone. Refused
    # during a task sequence, client setup or installation.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER TimeoutMinutes
    # How long to wait for client setup.
    #
    # .PARAMETER DryRun
    # Read the state and list the command only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorClientUninstall -ComputerName 'WS01' -DryRun
    #
    # # Lists the command. Nothing changes.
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
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [ValidateRange(5, 180)]
        [int]$TimeoutMinutes = 30,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Remove the client'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockP20Setup
            ArgumentList = @('Uninstall', '', '', $false, $TimeoutMinutes, $script:scriptBlockP20Busy.ToString(), $script:scriptBlockP20SetupRead.ToString())
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Get-DeviceInspectorClientInstallScript {
    # .SYNOPSIS
    # Returns the default install script text, which the user can edit.
    #
    # .DESCRIPTION
    # Changes nothing. The script downloads ccmsetup.exe from the management point, checks
    # the signature and starts it. It deletes no cache content.
    #
    # .PARAMETER ManagementPoint
    # The management point FQDN.
    #
    # .PARAMETER SiteCode
    # The site code.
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
    # Get-DeviceInspectorClientInstallScript -ManagementPoint 'mp01.contoso.com' -SiteCode 'XYZ'
    #
    # # The script text.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string]
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9.-]{1,255}\z')]
        [string]$ManagementPoint,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [switch]$UsePkiCert,

        [switch]$NoCrlCheck,

        [ValidatePattern('^[^"\x00-\x1F]{0,260}\z')]
        [string]$Source = '',

        [string]$SetupArgument = ''
    )

    process {
        $strStart = 'Start-Process -FilePath $strFile -ArgumentList "/mp:$strPoint /forceinstall SMSSITECODE=$strSite" -Wait'
        if ($UsePkiCert -or $NoCrlCheck -or $Source -or $SetupArgument) {
            # The chosen values are written into the line, which the person can edit.
            $hashtableChoice = New-DeviceInspectorClientSetupChoice -ManagementPoint $ManagementPoint -SiteCode $SiteCode `
                -UsePkiCert $UsePkiCert.IsPresent -NoCrlCheck $NoCrlCheck.IsPresent -Source $Source -SetupArgument $SetupArgument
            $objDevice = [pscustomobject]@{ ManagementPoint = ''; SiteCode = ''; ClientService = $true; ClientVersion = ''; CacheSizeMB = 0; UsePkiCert = $false; NoCrlCheck = $false; Property = $null }
            $strLine = [string](& $script:scriptBlockP27SetupArgument $objDevice $hashtableChoice)
            $strStart = 'Start-Process -FilePath $strFile -ArgumentList ''{0}'' -Wait' -f $strLine.Replace('''', '''''')
        }
        @(
            '$ErrorActionPreference = ''Stop'''
            ('$strPoint = ''{0}''' -f $ManagementPoint)
            ('$strSite = ''{0}''' -f $SiteCode)
            '$strFolder = Join-Path $env:windir (''Temp\DeviceInspector-ccmsetup-{0}'' -f [guid]::NewGuid().ToString(''N''))'
            '$null = New-Item -Path $strFolder -ItemType Directory'
            '$strFile = Join-Path $strFolder ''ccmsetup.exe'''
            '[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12'
            '$boolLoaded = $false'
            'foreach ($strScheme in ''https'', ''http'') {'
            '    try {'
            '        Invoke-WebRequest -Uri (''{0}://{1}/CCM_Client/ccmsetup.exe'' -f $strScheme, $strPoint) -OutFile $strFile -UseBasicParsing -TimeoutSec 120 -MaximumRedirection 0'
            '        $boolLoaded = $true'
            '        break'
            '    } catch {'
            '        Write-Warning (''Download over {0}: {1}'' -f $strScheme, $_.Exception.Message)'
            '    }'
            '}'
            'if (-not $boolLoaded) { throw ''ccmsetup.exe was not downloaded.'' }'
            '$objSignature = Get-AuthenticodeSignature -LiteralPath $strFile'
            '$objInfo = (Get-Item -LiteralPath $strFile).VersionInfo'
            '$strSubject = ''''; if ($null -ne $objSignature.SignerCertificate) { $strSubject = [string]$objSignature.SignerCertificate.Subject }'
            'if ($objSignature.Status -ne ''Valid'' -or $strSubject -notmatch ''(^|,\s*)CN="?Microsoft Corporation"?(,|$)'') { throw ''No valid signature of Microsoft Corporation.'' }'
            'if ($objInfo.OriginalFilename -ne ''ccmsetup.exe'' -or $objInfo.ProductName -notlike ''*Configuration Manager*'' -or $objInfo.FileVersion -notmatch ''^5\.\d+\.\d+\.\d+'') { throw ''The file is not ccmsetup.exe of Configuration Manager.'' }'
            $strStart
            'Remove-Item -LiteralPath $strFolder -Recurse -Force -ErrorAction SilentlyContinue'
        ) -join [System.Environment]::NewLine
    }
}

function Invoke-DeviceInspectorClientInstallScript {
    # .SYNOPSIS
    # Runs an edited client install script on a device.
    #
    # .DESCRIPTION
    # Refused during a task sequence, client setup or installation. The dry run checks the
    # syntax and runs nothing. The script text and its errors are not logged.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ScriptText
    # The script.
    #
    # .PARAMETER DryRun
    # Check only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorClientInstallScript -ComputerName 'WS01' -ScriptText $strText -DryRun
    #
    # # Checks the syntax on WS01.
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
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ScriptText,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Run the client install script'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockP20SetupScript
            ArgumentList = @($ScriptText, $script:scriptBlockP20Busy.ToString())
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}
