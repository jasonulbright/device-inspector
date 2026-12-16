Set-StrictMode -Version Latest

# Client and WMI repairs: message queue (Z-254), client certificates (Z-255), the WMI
# repository (Z-262, Z-263, Z-265), the root\ccm namespace (Z-264), the DLL registration
# (Z-266) and the machine-wide DCOM permissions (Z-267 to Z-272). Dot-sourced after
# DeviceInspectorActions.ps1 and DeviceInspector.P20.Guard.ps1.
#
# A repair reads the state first, refuses during a task sequence, client setup or
# installation, acts only on the evidence that its comment names, and tests again after
# the change. A backup of deleted certificates and of a deleted DCOM value stays in %windir%\Temp.

#region Remote script blocks

# Read only. The state of the WMI repository from winmgmt.
$script:scriptBlockP20WmiState = {
    $ErrorActionPreference = 'Continue'
    $global:LASTEXITCODE = 0
    $arrOutput = @(& (Join-Path -Path $env:windir -ChildPath 'System32\wbem\winmgmt.exe') /verifyrepository 2>&1 | ForEach-Object { ([string]$_).Replace([string][char]0, '').Trim() } | Where-Object { $_ })
    $intCode = $LASTEXITCODE
    $strText = $arrOutput -join ' '
    $strState = 'Unknown'
    if ($intCode -eq 0 -and $strText -notmatch 'inconsistent') { $strState = 'Consistent' }
    # 1358 (ERROR_INTERNAL_DB_CORRUPTION) is the exit code of an inconsistent repository.
    if ($intCode -eq 1358 -or $strText -match 'is inconsistent') { $strState = 'Inconsistent' }
    [pscustomobject]@{ State = $strState; ExitCode = $intCode; Text = $strText }
}

$script:scriptBlockP20Repair = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][ValidateSet('SalvageWmiRepository', 'ResetWmiRepository', 'DeleteClientNamespace', 'RegisterLibrary', 'CleanMessageQueue', 'DeleteClientCertificate')][string]$Repair,
        [Parameter(Mandatory = $true)][string]$BusyText,
        [Parameter(Mandatory = $true)][string]$WmiStateText,
        [Parameter(Mandatory = $false)][string]$WinmgmtPath = ''
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockResult = {
        param([bool]$boolSucceeded, [string]$strSummary)
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
    }
    $strStamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $strBackupFolder = Join-Path -Path $env:windir -ChildPath 'Temp'
    $strWinmgmt = $WinmgmtPath
    if (-not $strWinmgmt) { $strWinmgmt = Join-Path -Path $env:windir -ChildPath 'System32\wbem\winmgmt.exe' }
    $scriptBlockClientAnswer = {
        for ($intTry = 0; $intTry -lt 3; $intTry++) {
            if ($intTry -gt 0) { Start-Sleep -Seconds 5 }
            try {
                $objClient = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
                if ($null -ne $objClient) { return $true }
            } catch {
                Write-Debug -Message $_.Exception.Message
            }
        }
        return $false
    }
    $scriptBlockWinmgmt = {
        param([string[]]$arrArgument)
        $ErrorActionPreference = 'Continue'
        $arrOutput = @(& $strWinmgmt @arrArgument 2>&1 | ForEach-Object { ([string]$_).Replace([string][char]0, '').Trim() } | Where-Object { $_ })
        $listStep.Add(('winmgmt {0}: exit code {1}. {2}' -f ($arrArgument -join ' '), $LASTEXITCODE, ($arrOutput -join ' ')))
    }
    $scriptBlockWaitService = {
        param([string]$strName, [string]$strState)
        (Get-Service -Name $strName).WaitForStatus($strState, [TimeSpan]::FromSeconds(180))
    }

    try {
        $strBusy = [string](& ([scriptblock]::Create($BusyText)))
        if ($strBusy) {
            return (& $scriptBlockResult $false ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy))
        }
        switch ($Repair) {
            { $_ -eq 'SalvageWmiRepository' -or $_ -eq 'ResetWmiRepository' } {
                $scriptBlockState = [scriptblock]::Create($WmiStateText)
                $objState = & $scriptBlockState
                $listStep.Add(('WMI repository: {0} (exit code {1}). {2}' -f $objState.State, $objState.ExitCode, $objState.Text))
                if ($objState.State -ne 'Inconsistent') {
                    return (& $scriptBlockResult ($objState.State -eq 'Consistent') ('The WMI repository is {0}. The tool repairs only a repository that winmgmt reports as inconsistent. Nothing changed.' -f $objState.State.ToLowerInvariant()))
                }
                if ($DryRun) {
                    $listStep.Add('Dry run: would back up the repository and run winmgmt /salvagerepository.')
                    if ($Repair -eq 'ResetWmiRepository') { $listStep.Add('Dry run: would run winmgmt /resetrepository when the repository is still inconsistent.') }
                    return (& $scriptBlockResult $true 'Dry run: the repository is inconsistent. Nothing changed.')
                }
                & $scriptBlockWinmgmt @('/backup', (Join-Path -Path $strBackupFolder -ChildPath ('DeviceInspector-wmi-{0}.rec' -f $strStamp)))
                if ($LASTEXITCODE -ne 0) { return (& $scriptBlockResult $false 'The backup of the WMI repository failed. Nothing was repaired.') }
                & $scriptBlockWinmgmt @('/salvagerepository')
                $objState = & $scriptBlockState
                $listStep.Add(('After the salvage: {0}.' -f $objState.State))
                if ($Repair -eq 'ResetWmiRepository' -and $objState.State -eq 'Inconsistent') {
                    & $scriptBlockWinmgmt @('/resetrepository')
                    $objState = & $scriptBlockState
                    $listStep.Add(('After the reset: {0}. Products that add WMI classes, such as the Configuration Manager client, need a repair or a new installation.' -f $objState.State))
                }
                if ($objState.State -ne 'Consistent') { return (& $scriptBlockResult $false 'The WMI repository is not consistent after the repair.') }
                return (& $scriptBlockResult $true 'The WMI repository is consistent.')
            }
            'DeleteClientNamespace' {
                # Evidence: WMI answers, root\ccm is there, and SMS_Client does not answer three times.
                $null = Get-CimInstance -ClassName 'Win32_OperatingSystem'
                $objNamespace = @(Get-CimInstance -Namespace 'root' -ClassName '__NAMESPACE' | Where-Object { $_.Name -ieq 'ccm' })
                if ($objNamespace.Count -eq 0) { return (& $scriptBlockResult $true 'The namespace root\ccm is not there. Nothing changed.') }
                if (& $scriptBlockClientAnswer) {
                    return (& $scriptBlockResult $false 'The client answers in root\ccm. The tool deletes the namespace only when the client does not answer. Nothing changed.')
                }
                $listStep.Add('SMS_Client in root\ccm does not answer in three reads. Other WMI classes answer.')
                if ($DryRun) {
                    $listStep.Add('Dry run: would delete the namespace root\ccm.')
                    return (& $scriptBlockResult $true 'Dry run: the namespace is broken. Nothing changed.')
                }
                Remove-CimInstance -InputObject $objNamespace[0]
                if (@(Get-CimInstance -Namespace 'root' -ClassName '__NAMESPACE' | Where-Object { $_.Name -ieq 'ccm' }).Count -gt 0) {
                    return (& $scriptBlockResult $false 'The namespace root\ccm is still there.')
                }
                return (& $scriptBlockResult $true 'The namespace root\ccm is deleted. Install the client again.')
            }
            'RegisterLibrary' {
                $arrName = @('actxprxy.dll', 'atl.dll', 'Bitsprx2.dll', 'Bitsprx3.dll', 'browseui.dll', 'cryptdlg.dll', 'dssenh.dll', 'gpkcsp.dll', 'initpki.dll', 'jscript.dll', 'mshtml.dll', 'msi.dll', 'mssip32.dll', 'msxml3.dll', 'msxml3r.dll', 'msxml6.dll', 'msxml6r.dll', 'muweb.dll', 'ole32.dll', 'oleaut32.dll', 'Qmgr.dll', 'Qmgrprxy.dll', 'rsaenh.dll', 'sccbase.dll', 'scrrun.dll', 'shdocvw.dll', 'shell32.dll', 'slbcsp.dll', 'softpub.dll', 'urlmon.dll', 'userenv.dll', 'vbscript.dll', 'Winhttp.dll', 'wintrust.dll', 'wuapi.dll', 'wuaueng.dll', 'wuaueng1.dll', 'wucltui.dll', 'wucltux.dll', 'wups.dll', 'wups2.dll', 'wuweb.dll', 'wuwebv.dll', 'wbem\wmisvc.dll', 'Xpob2res.dll')
                $arrFile = @($arrName | ForEach-Object { Join-Path -Path $env:windir -ChildPath ('System32\{0}' -f $_) } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
                $listStep.Add(('Libraries of the list: {0}. On this device: {1}.' -f $arrName.Count, $arrFile.Count))
                if ($DryRun) {
                    $listStep.Add(('Dry run: would run regsvr32.exe /s for {0} libraries.' -f $arrFile.Count))
                    return (& $scriptBlockResult $true 'Dry run: the device answers. Nothing changed.')
                }
                $intDone = 0
                foreach ($strFile in $arrFile) {
                    $objProcess = Start-Process -FilePath (Join-Path -Path $env:windir -ChildPath 'System32\regsvr32.exe') -ArgumentList ('/s "{0}"' -f $strFile) -PassThru -WindowStyle Hidden
                    $null = $objProcess.Handle
                    if (-not $objProcess.WaitForExit(60000)) {
                        $listStep.Add(('{0}: regsvr32 did not end in 60 seconds (process {1}).' -f (Split-Path -Path $strFile -Leaf), $objProcess.Id))
                        continue
                    }
                    if ($objProcess.ExitCode -eq 0) {
                        $intDone++
                    } else {
                        # Many system libraries have no DllRegisterServer entry point (exit code 4).
                        $listStep.Add(('{0}: exit code {1}.' -f (Split-Path -Path $strFile -Leaf), $objProcess.ExitCode))
                    }
                }
                return (& $scriptBlockResult ($intDone -gt 0) ('regsvr32 registered {0} of {1} libraries. The steps name the others.' -f $intDone, $arrFile.Count))
            }
            'CleanMessageQueue' {
                $strFolder = [string](Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\SMS\Client\Configuration\Client Properties' -ErrorAction SilentlyContinue).'Local SMS Path'
                if (-not $strFolder) { $strFolder = Join-Path -Path $env:windir -ChildPath 'CCM' }
                $strQueue = Join-Path -Path $strFolder -ChildPath 'ServiceData\Messaging\EndpointQueues'
                if (-not (Test-Path -LiteralPath $strQueue -PathType Container)) { return (& $scriptBlockResult $false ('The queue folder {0} is not on the device. Nothing changed.' -f $strQueue)) }
                $scriptBlockList = { @(Get-ChildItem -LiteralPath $strQueue -Recurse -File | Where-Object { $_.Extension -in '.msg', '.que' }) }
                $arrMessage = @(& $scriptBlockList)
                $listStep.Add(('Queue files: {0}.' -f $arrMessage.Count))
                if ($arrMessage.Count -eq 0) { return (& $scriptBlockResult $true 'The message queue is empty. Nothing changed.') }
                if ($DryRun) {
                    $listStep.Add(('Dry run: would stop CcmExec, delete {0} queue files and start CcmExec.' -f $arrMessage.Count))
                    return (& $scriptBlockResult $true 'Dry run: the queue has files. Nothing changed.')
                }
                Stop-Service -Name 'CcmExec' -Force -WarningAction SilentlyContinue
                try {
                    & $scriptBlockWaitService 'CcmExec' 'Stopped'
                    $arrMessage = @(& $scriptBlockList)
                    foreach ($objFile in $arrMessage) { Remove-Item -LiteralPath $objFile.FullName -Force }
                    $listStep.Add(('Deleted {0} queue files.' -f $arrMessage.Count))
                } finally {
                    Start-Service -Name 'CcmExec'
                }
                & $scriptBlockWaitService 'CcmExec' 'Running'
                if (-not (& $scriptBlockClientAnswer)) { return (& $scriptBlockResult $false 'CcmExec runs, but the client does not answer yet. Check again.') }
                return (& $scriptBlockResult $true 'The message queue is empty. CcmExec runs and the client answers.')
            }
            'DeleteClientCertificate' {
                $strKey = 'HKLM:\SOFTWARE\Microsoft\SystemCertificates\SMS\Certificates'
                $arrCertificate = @()
                if (Test-Path -LiteralPath $strKey) { $arrCertificate = @(Get-ChildItem -LiteralPath $strKey) }
                $listStep.Add(('Certificates in the SMS store: {0}.' -f $arrCertificate.Count))
                if ($arrCertificate.Count -eq 0) { return (& $scriptBlockResult $false 'The SMS certificate store has no certificate. Nothing changed.') }
                if ($DryRun) {
                    $listStep.Add(('Dry run: would export the store, delete {0} certificates and restart CcmExec.' -f $arrCertificate.Count))
                    return (& $scriptBlockResult $true 'Dry run: the store has certificates. Nothing changed.')
                }
                $strBackup = Join-Path -Path $strBackupFolder -ChildPath ('DeviceInspector-smscert-{0}.reg' -f $strStamp)
                $objExport = Start-Process -FilePath 'reg.exe' -ArgumentList ('export "HKLM\SOFTWARE\Microsoft\SystemCertificates\SMS" "{0}" /y' -f $strBackup) -Wait -PassThru -WindowStyle Hidden
                if ($objExport.ExitCode -ne 0) { return (& $scriptBlockResult $false 'The backup of the certificate store failed. Nothing changed.') }
                $listStep.Add(('Exported the store to {0}.' -f $strBackup))
                Stop-Service -Name 'CcmExec' -Force -WarningAction SilentlyContinue
                try {
                    & $scriptBlockWaitService 'CcmExec' 'Stopped'
                    foreach ($objKey in $arrCertificate) { Remove-Item -LiteralPath $objKey.PSPath -Recurse -Force }
                } finally {
                    Start-Service -Name 'CcmExec'
                }
                for ($intTry = 0; $intTry -lt 24 -and @(Get-ChildItem -LiteralPath $strKey -ErrorAction SilentlyContinue).Count -eq 0; $intTry++) {
                    Start-Sleep -Seconds 5
                }
                $intNew = @(Get-ChildItem -LiteralPath $strKey -ErrorAction SilentlyContinue).Count
                if ($intNew -eq 0) { return (& $scriptBlockResult $false 'The client has not made new certificates yet. Read CertificateMaintenance.log.') }
                return (& $scriptBlockResult $true ('The client made {0} new certificates. The site can require a new approval of the device.' -f $intNew))
            }
        }
    } catch {
        $listDetail.Add(('{0}: {1}' -f $Repair, $_.Exception.Message))
        & $scriptBlockResult $false 'The repair failed. The action log has the reason.'
    }
}

# Reads or resets one machine-wide DCOM permission in HKLM\SOFTWARE\Microsoft\Ole. The
# reset deletes the local value, so that Windows uses its built-in default. It never
# writes a fixed security descriptor, because the built-in default differs by Windows
# version. A Group Policy value wins over the local value, so the reset is refused then.
$script:scriptBlockP20Dcom = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][ValidateSet('DefaultLaunchPermission', 'MachineAccessRestriction', 'MachineLaunchRestriction')][string]$Name,
        [Parameter(Mandatory = $true)][bool]$Reset,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$BusyText
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockResult = {
        param([bool]$boolSucceeded, [string]$strSummary, [string]$strSddl)
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Sddl = $strSddl }
    }
    try {
        $strKey = 'HKLM:\SOFTWARE\Microsoft\Ole'
        $objKey = Get-ItemProperty -LiteralPath $strKey
        $strSddl = ''
        if ($null -ne $objKey.PSObject.Properties[$Name]) {
            $objDescriptor = New-Object -TypeName 'System.Security.AccessControl.RawSecurityDescriptor' -ArgumentList ([byte[]]$objKey.$Name), 0
            $strSddl = $objDescriptor.GetSddlForm([System.Security.AccessControl.AccessControlSections]::All)
        }
        $objPolicy = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DCOM' -ErrorAction SilentlyContinue
        $boolPolicy = ($null -ne $objPolicy -and $null -ne $objPolicy.PSObject.Properties[$Name])
        if ($strSddl) { $listStep.Add(('{0}: {1}' -f $Name, $strSddl)) } else { $listStep.Add(('{0}: no local value. Windows uses its built-in default.' -f $Name)) }
        if ($boolPolicy) { $listStep.Add(('Group Policy sets {0} to {1}. It wins over the local value.' -f $Name, [string]$objPolicy.$Name)) }
        if (-not $Reset) { return (& $scriptBlockResult $true ('{0} is read. Nothing changed.' -f $Name) $strSddl) }
        if ($boolPolicy) { return (& $scriptBlockResult $false ('Group Policy sets {0}. Change the policy. Nothing changed.' -f $Name) $strSddl) }
        if (-not $strSddl) { return (& $scriptBlockResult $true ('{0} already has the built-in default. Nothing changed.' -f $Name) '') }
        $strBusy = [string](& ([scriptblock]::Create($BusyText)))
        if ($strBusy) { return (& $scriptBlockResult $false ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy) $strSddl) }
        if ($DryRun) {
            $listStep.Add(('Dry run: would save the value {0} to a file and delete it.' -f $Name))
            return (& $scriptBlockResult $true 'Dry run: the value is there. Nothing changed.' $strSddl)
        }
        # A file with this one value only. The whole key holds protected subkeys that an import cannot write.
        $strBackup = Join-Path -Path $env:windir -ChildPath ('Temp\DeviceInspector-dcom-{0}-{1}.reg' -f $Name, (Get-Date -Format 'yyyyMMdd-HHmmss'))
        $strHex = (@([byte[]]$objKey.$Name) | ForEach-Object { '{0:x2}' -f $_ }) -join ','
        Set-Content -LiteralPath $strBackup -Encoding Unicode -Value @('Windows Registry Editor Version 5.00', '', '[HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Ole]', ('"{0}"=hex:{1}' -f $Name, $strHex))
        $listStep.Add(('Saved the value to {0}.' -f $strBackup))
        Remove-ItemProperty -LiteralPath $strKey -Name $Name
        if ($null -ne (Get-ItemProperty -LiteralPath $strKey).PSObject.Properties[$Name]) { return (& $scriptBlockResult $false ('The value {0} is still there.' -f $Name) $strSddl) }
        & $scriptBlockResult $true ('{0} has the built-in default of Windows again. Restart the device to apply it to running services.' -f $Name) ''
    } catch {
        [pscustomobject]@{ Succeeded = $false; Summary = ('The permission {0} cannot be read or changed. The action log has the reason.' -f $Name); Steps = @($listStep); Sddl = ''; Detail = @('{0}: {1}' -f $Name, $_.Exception.Message) }
    }
}

#endregion Remote script blocks

function Get-DeviceInspectorWmiRepositoryState {
    # .SYNOPSIS
    # Runs winmgmt /verifyrepository on a device.
    #
    # .DESCRIPTION
    # Changes nothing. State is Consistent, Inconsistent or Unknown.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Get-DeviceInspectorWmiRepositoryState -ComputerName 'WS01'
    #
    # # State = Consistent
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, State, ExitCode, Text.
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
        $hashtableInvoke = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockP20WmiState }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableInvoke['Credential'] = $Credential
        }
        $objRaw = @(Invoke-ActionDeviceScript @hashtableInvoke) | Select-Object -Last 1
        [pscustomobject]@{
            ComputerName = $ComputerName
            State        = [string]$objRaw.State
            ExitCode     = [int]$objRaw.ExitCode
            Text         = [string]$objRaw.Text
        }
    }
}

function Invoke-DeviceInspectorRepair {
    # .SYNOPSIS
    # Runs one client or WMI repair on a device.
    #
    # .DESCRIPTION
    # Refuses during a task sequence, client setup or installation. SalvageWmiRepository
    # and ResetWmiRepository act only on a repository that winmgmt reports as
    # inconsistent; the reset runs only when the salvage did not help.
    # DeleteClientNamespace acts only when the client does not answer in root\ccm.
    # CleanMessageQueue and DeleteClientCertificate restart the client service.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Name
    # The repair.
    #
    # .PARAMETER DryRun
    # Read the state and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorRepair -ComputerName 'WS01' -Name 'SalvageWmiRepository' -DryRun
    #
    # # Verifies the repository and lists what the repair would do.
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
        [ValidateSet('SalvageWmiRepository', 'ResetWmiRepository', 'DeleteClientNamespace', 'RegisterLibrary', 'CleanMessageQueue', 'DeleteClientCertificate')]
        [string]$Name,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableTitle = @{
            SalvageWmiRepository    = 'Salvage the WMI repository'
            ResetWmiRepository      = 'Reset the WMI repository'
            DeleteClientNamespace   = 'Delete the root\ccm namespace'
            RegisterLibrary         = 'Register common libraries'
            CleanMessageQueue       = 'Clean up the client message queue'
            DeleteClientCertificate = 'Delete the client certificates'
        }
        $hashtableAction = @{
            Action       = $hashtableTitle[$Name]
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockP20Repair
            ArgumentList = @($Name, $script:scriptBlockP20Busy.ToString(), $script:scriptBlockP20WmiState.ToString())
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Get-DeviceInspectorDcomPermission {
    # .SYNOPSIS
    # Reads the machine-wide DCOM permissions of a device.
    #
    # .DESCRIPTION
    # Changes nothing. Returns one row for DefaultLaunchPermission,
    # MachineAccessRestriction and MachineLaunchRestriction, with the SDDL of the local
    # value. An empty SDDL means that Windows uses its built-in default.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Get-DeviceInspectorDcomPermission -ComputerName 'WS01'
    #
    # # Three rows.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, Name, Sddl, Succeeded, Note.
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
        foreach ($strName in 'DefaultLaunchPermission', 'MachineAccessRestriction', 'MachineLaunchRestriction') {
            $hashtableInvoke = @{
                ComputerName = $ComputerName
                ScriptBlock  = $script:scriptBlockP20Dcom
                ArgumentList = @($true, $strName, $false, '')
            }
            if ($PSBoundParameters.ContainsKey('Credential')) {
                $hashtableInvoke['Credential'] = $Credential
            }
            $objRaw = @(Invoke-ActionDeviceScript @hashtableInvoke) | Select-Object -Last 1
            [pscustomobject]@{
                ComputerName = $ComputerName
                Name         = $strName
                Sddl         = [string]$objRaw.Sddl
                Succeeded    = [bool]$objRaw.Succeeded
                Note         = (@($objRaw.Steps) -join ' ')
            }
        }
    }
}

function Invoke-DeviceInspectorDcomPermissionReset {
    # .SYNOPSIS
    # Resets one machine-wide DCOM permission of a device to the Windows default.
    #
    # .DESCRIPTION
    # Deletes the local registry value after a backup of the value to a .reg file in
    # %windir%\Temp, so that Windows uses its built-in default. Refused when Group Policy sets the permission, and during a
    # task sequence, client setup or installation.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Name
    # The permission.
    #
    # .PARAMETER DryRun
    # Read the state and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorDcomPermissionReset -ComputerName 'WS01' -Name 'MachineLaunchRestriction' -DryRun
    #
    # # Shows the current value. Nothing changes.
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
        [ValidateSet('DefaultLaunchPermission', 'MachineAccessRestriction', 'MachineLaunchRestriction')]
        [string]$Name,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = ('Reset {0}' -f $Name)
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockP20Dcom
            ArgumentList = @($Name, $true, $script:scriptBlockP20Busy.ToString())
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}
