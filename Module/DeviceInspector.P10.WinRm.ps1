Set-StrictMode -Version Latest

# Turns on WinRM on a device that has none, over DCOM, and puts the device back.
# The module dot-sources this file, so its functions belong to DeviceInspectorCommon.
#
# The device script below runs in its own process on the device (Win32_Process.Create),
# so it finishes when the connection from this computer drops. Before it changes
# anything, it writes the earlier state to HKLM\SOFTWARE\DeviceInspector\WinRM. Only
# administrators can write there. The restore reads that record. This computer reads
# the result of a run from the same key with StdRegProv.
#
# The command line that starts the process holds only this script, a fixed operation
# name and a run ID that this file makes. No text from a caller goes into it.

#region Device script

# Runs on the device as Windows PowerShell. $strOperation and $strRunId are set in
# front of it. Keep it short: the encoded command line has a limit of 32767 characters.
$script:scriptBlockChangeWinRm = {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $strStateKey = 'SOFTWARE\DeviceInspector\WinRM'
    $strWsmanKey = 'SOFTWARE\Microsoft\Windows\CurrentVersion\WSMAN'
    $strSystemKey = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    $strServiceKey = 'SYSTEM\CurrentControlSet\Services\WinRM'
    $strToken = 'LocalAccountTokenFilterPolicy'
    $objHive = [Microsoft.Win32.Registry]::LocalMachine
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'

    function Write-State([string]$Name, $Value) {
        $objKey = $objHive.CreateSubKey($strStateKey)
        $objKey.SetValue($Name, [string](ConvertTo-Json -InputObject $Value -Depth 8 -Compress))
        $objKey.Flush()
        $objKey.Close()
    }
    function Read-Value([string]$Path, [string]$Name) {
        $objKey = $objHive.OpenSubKey($Path)
        if ($null -eq $objKey) { return $null }
        $objValue = $objKey.GetValue($Name, $null)
        $objKey.Close()
        return $objValue
    }
    function Get-Tree([string]$Path) {
        $objKey = $objHive.OpenSubKey($Path)
        if ($null -eq $objKey) { return }
        $arrValue = @(foreach ($strName in $objKey.GetValueNames()) {
                $strKind = [string]$objKey.GetValueKind($strName)
                $objData = $objKey.GetValue($strName, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                if ($strKind -eq 'Binary') { $objData = [Convert]::ToBase64String([byte[]]$objData) }
                @{ Name = $strName; Kind = $strKind; Data = $objData }
            })
        @{ Path = $Path; Values = $arrValue }
        foreach ($strSub in $objKey.GetSubKeyNames()) { Get-Tree ('{0}\{1}' -f $Path, $strSub) }
        $objKey.Close()
    }
    function Get-Snapshot {
        $objService = Get-CimInstance -ClassName 'Win32_Service' -Filter "Name='WinRM'"
        $arrRule = @(foreach ($objRule in @(Get-NetFirewallRule -Name 'WINRM*')) {
                @{
                    Name          = [string]$objRule.Name
                    Enabled       = [string]$objRule.Enabled
                    Profile       = [string]$objRule.Profile
                    RemoteAddress = @(($objRule | Get-NetFirewallAddressFilter).RemoteAddress)
                }
            })
        @{
            TakenUtc = [datetime]::UtcNow.ToString('s')
            Running  = [string]$objService.State -eq 'Running'
            Start    = [string]$objService.StartMode
            Delayed  = Read-Value $strServiceKey 'DelayedAutostart'
            Token    = Read-Value $strSystemKey $strToken
            Rules    = $arrRule
            Keys     = @(foreach ($strPart in 'Listener', 'Plugin', 'Service') { Get-Tree ('{0}\{1}' -f $strWsmanKey, $strPart) })
        }
    }
    function Set-Snapshot($Snapshot) {
        if ((Get-Service -Name 'WinRM').Status -ne 'Stopped') { Stop-Service -Name 'WinRM' -Force }
        # Keys that the record does not hold are new. The deepest go first.
        $arrKept = @($Snapshot.Keys | ForEach-Object { $_.Path })
        $arrNow = @(foreach ($strPart in 'Listener', 'Plugin', 'Service') { Get-Tree ('{0}\{1}' -f $strWsmanKey, $strPart) })
        foreach ($strPath in @($arrNow | ForEach-Object { $_.Path } | Sort-Object -Property Length -Descending)) {
            if ($arrKept -notcontains $strPath) { $objHive.DeleteSubKeyTree($strPath, $false) }
        }
        foreach ($objEntry in @($Snapshot.Keys)) {
            $objNow = @($arrNow | Where-Object { $_.Path -eq $objEntry.Path })
            $strBefore = (@($objEntry.Values) | Sort-Object -Property { $_.Name } | ForEach-Object { '{0}|{1}|{2}' -f $_.Name, $_.Kind, (@($_.Data) -join ';') }) -join "`n"
            if ($objNow.Count -eq 1) {
                $strNow = (@($objNow[0].Values) | Sort-Object -Property { $_.Name } | ForEach-Object { '{0}|{1}|{2}' -f $_.Name, $_.Kind, (@($_.Data) -join ';') }) -join "`n"
                if ($strNow -ceq $strBefore) { continue }
            }
            $objKey = $objHive.CreateSubKey($objEntry.Path)
            $arrName = @($objEntry.Values | ForEach-Object { $_.Name })
            foreach ($strName in $objKey.GetValueNames()) {
                if ($arrName -notcontains $strName) { $objKey.DeleteValue($strName) }
            }
            foreach ($objValue in @($objEntry.Values)) {
                $objData = $objValue.Data
                switch ($objValue.Kind) {
                    'Binary' { $objData = [Convert]::FromBase64String($objData) }
                    'MultiString' { $objData = [string[]]@($objData) }
                    'DWord' { $objData = [int]$objData }
                    'QWord' { $objData = [long]$objData }
                }
                $objKey.SetValue($objValue.Name, $objData, [Microsoft.Win32.RegistryValueKind]$objValue.Kind)
            }
            $objKey.Close()
        }
        $objKey = $objHive.CreateSubKey($strSystemKey)
        if ($null -eq $Snapshot.Token) { $objKey.DeleteValue($strToken, $false) } else { $objKey.SetValue($strToken, [int]$Snapshot.Token, 'DWord') }
        $objKey.Close()
        $arrRuleName = @($Snapshot.Rules | ForEach-Object { $_.Name })
        foreach ($objRule in @(Get-NetFirewallRule -Name 'WINRM*')) {
            if ($arrRuleName -notcontains $objRule.Name) { Disable-NetFirewallRule -Name $objRule.Name }
        }
        # A rule that fails must not keep the service settings from going back.
        $listRuleError = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $arrRuleNow = @(Get-NetFirewallRule -Name 'WINRM*')
        foreach ($objBefore in @($Snapshot.Rules)) {
            $objRule = @($arrRuleNow | Where-Object { $_.Name -eq $objBefore.Name }) | Select-Object -First 1
            if ($null -eq $objRule) {
                $listStep.Add(('The firewall rule {0} is not on the device now. It was not put back.' -f $objBefore.Name))
                continue
            }
            try {
                $arrAddress = @(($objRule | Get-NetFirewallAddressFilter).RemoteAddress)
                if ([string]$objRule.Enabled -ne $objBefore.Enabled -or [string]$objRule.Profile -ne $objBefore.Profile -or ($arrAddress -join ';') -ne (@($objBefore.RemoteAddress) -join ';')) {
                    Set-NetFirewallRule -Name $objBefore.Name -Enabled $objBefore.Enabled -Profile ($objBefore.Profile -split ', ') -RemoteAddress @($objBefore.RemoteAddress)
                }
            } catch {
                $listRuleError.Add(('{0}: {1}' -f $objBefore.Name, $_.Exception.Message))
                $listStep.Add(('The firewall rule {0} could not be put back.' -f $objBefore.Name))
            }
        }
        $strStart = @{ Auto = 'Automatic'; Manual = 'Manual'; Disabled = 'Disabled' }[[string]$Snapshot.Start]
        Set-Service -Name 'WinRM' -StartupType $strStart
        $objKey = $objHive.OpenSubKey($strServiceKey, $true)
        if ($null -ne $objKey) {
            if ($null -eq $Snapshot.Delayed) { $objKey.DeleteValue('DelayedAutostart', $false) } else { $objKey.SetValue('DelayedAutostart', [int]$Snapshot.Delayed, 'DWord') }
            $objKey.Close()
        }
        if ($Snapshot.Running) { Start-Service -Name 'WinRM' }
        # The record stays, so a later restore can try these rules again.
        if ($listRuleError.Count -gt 0) { throw ('Firewall rules: {0}' -f ($listRuleError -join '; ')) }
    }
    function Remove-Record {
        $objKey = $objHive.OpenSubKey($strStateKey, $true)
        if ($null -ne $objKey) {
            $objKey.DeleteValue('Snapshot', $false)
            $objKey.Close()
        }
    }

    $objMutex = New-Object -TypeName 'System.Threading.Mutex' -ArgumentList $false, 'Global\DeviceInspectorWinRm'
    try { $boolOwner = $objMutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $boolOwner = $true }
    if (-not $boolOwner) { return }
    $boolSucceeded = $false
    $strCode = 'Failed'
    $strError = ''
    try {
        $strRecord = Read-Value $strStateKey 'Snapshot'
        if ($strOperation -eq 'Enable') {
            $objBefore = ConvertTo-Json -InputObject (Get-Snapshot) -Depth 8 -Compress | ConvertFrom-Json
            if ([string]::IsNullOrEmpty($strRecord)) {
                Write-State 'Snapshot' $objBefore
                $listStep.Add('Wrote the earlier state to the device.')
            } else {
                $listStep.Add('Kept the record of an earlier run. A restore returns to that state.')
            }
            try {
                $null = Enable-PSRemoting -Force -Confirm:$false
                $listStep.Add('Enable-PSRemoting ended.')
                if ((Get-Service -Name 'WinRM').Status -ne 'Running') { throw 'The WinRM service does not run.' }
                if (@(Get-Tree ('{0}\Listener' -f $strWsmanKey)).Count -lt 2) { throw 'The device has no WinRM listener.' }
                $boolSucceeded = $true
                $strCode = 'Enabled'
            } catch {
                $strError = [string]$_.Exception.Message
                $listStep.Add('Turning on WinRM failed.')
                try {
                    Set-Snapshot $objBefore
                    if ([string]::IsNullOrEmpty($strRecord)) { Remove-Record }
                    $strCode = 'RolledBack'
                    $listStep.Add('Put the state from before this run back.')
                } catch {
                    $strCode = 'RollbackFailed'
                    $strError = '{0} Restore: {1}' -f $strError, $_.Exception.Message
                }
            }
        } elseif ($strOperation -eq 'Restore') {
            if ([string]::IsNullOrEmpty($strRecord)) {
                $strCode = 'NoRecord'
            } else {
                Set-Snapshot ($strRecord | ConvertFrom-Json)
                Remove-Record
                $boolSucceeded = $true
                $strCode = 'Restored'
                $listStep.Add('Put the earlier state back and removed the record.')
            }
        }
    } catch {
        $strError = [string]$_.Exception.Message
    } finally {
        Write-State 'Result' @{ RunId = $strRunId; Succeeded = $boolSucceeded; Code = $strCode; Steps = @($listStep); Error = $strError }
        $objMutex.ReleaseMutex()
    }
}

#endregion Device script

#region Private helpers

function Get-WinRmCommandLine {
    # .SYNOPSIS
    # Builds the command line that runs the device script.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][ValidateSet('Enable', 'Restore')][string]$Operation,
        [Parameter(Mandatory = $true)][guid]$RunId,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z]:\\[A-Za-z0-9_ \\]{1,100}\z')][string]$WindowsDirectory
    )

    process {
        # Comment lines and indentation are left out to keep the command line short.
        $arrLine = @($script:scriptBlockChangeWinRm.ToString() -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' -and -not $_.StartsWith('#') })
        $strText = "`$strOperation='{0}'`n`$strRunId='{1}'`n{2}" -f $Operation, $RunId, ($arrLine -join "`n")
        $strEncoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($strText))
        '"{0}\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -EncodedCommand {1}' -f $WindowsDirectory, $strEncoded
    }
}

function New-WinRmDcomSession {
    # .SYNOPSIS
    # Opens a CIM session over DCOM with packet privacy.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([object])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        # A credential of the session is the default. A target that refused the account throws before any attempt.
        $objCredentialUse = Resolve-InspectorCredential -ComputerName $ComputerName -Credential $Credential
        $hashtableArgument = @{
            ComputerName  = $ComputerName
            SessionOption = New-CimSessionOption -PacketPrivacy -PacketIntegrity -Impersonation Impersonate
            ErrorAction   = 'Stop'
        }
        if ($null -ne $objCredentialUse) {
            $hashtableArgument['Credential'] = $objCredentialUse
        }
        $objSession = New-CimSession @hashtableArgument
        if ($null -eq $objCredentialUse) {
            return $objSession
        }
        # A DCOM session checks the account at the first call, so one cheap read proves the logon here.
        try {
            $null = Get-CimInstance -CimSession $objSession -ClassName 'Win32_OperatingSystem' -Property 'Caption' -ErrorAction Stop
        } catch {
            $objFailure = $_
            Remove-CimSession -CimSession $objSession -ErrorAction SilentlyContinue
            $exceptionRefused = Register-InspectorCredentialFailure -ComputerName $ComputerName -Credential $objCredentialUse -ErrorRecord $objFailure
            if ($null -ne $exceptionRefused) {
                throw $exceptionRefused
            }
            throw
        }
        $objSession
    }
}

function Invoke-WinRmRegistryMethod {
    # .SYNOPSIS
    # Calls one StdRegProv method for a key under HKEY_LOCAL_MACHINE.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([object])]
    param (
        [Parameter(Mandatory = $true)][object]$Session,
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $false)][string]$ValueName
    )

    process {
        $hashtableArgument = @{ hDefKey = [uint32]2147483650; sSubKeyName = $Key }
        if ($PSBoundParameters.ContainsKey('ValueName')) {
            $hashtableArgument['sValueName'] = $ValueName
        }
        Invoke-CimMethod -CimSession $Session -Namespace 'root\cimv2' -ClassName 'StdRegProv' -MethodName $Method -Arguments $hashtableArgument -ErrorAction Stop
    }
}

function Read-WinRmDeviceState {
    # .SYNOPSIS
    # Reads identity, service, listeners, firewall rules, policy and the record. Changes nothing.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Throws when a read fails. Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][object]$Session
    )

    process {
        $objSystem = Get-CimInstance -CimSession $Session -ClassName 'Win32_ComputerSystem' -ErrorAction Stop
        $objProduct = Get-CimInstance -CimSession $Session -ClassName 'Win32_ComputerSystemProduct' -ErrorAction Stop
        $objOs = Get-CimInstance -CimSession $Session -ClassName 'Win32_OperatingSystem' -ErrorAction Stop
        $objService = Get-CimInstance -CimSession $Session -ClassName 'Win32_Service' -Filter "Name='WinRM'" -ErrorAction Stop
        $objListener = Invoke-WinRmRegistryMethod -Session $Session -Method 'EnumKey' -Key 'SOFTWARE\Microsoft\Windows\CurrentVersion\WSMAN\Listener'
        if ($objListener.ReturnValue -ne 0) {
            throw ('The listener list cannot be read (code {0}).' -f $objListener.ReturnValue)
        }
        $arrRule = @(Get-NetFirewallRule -CimSession $Session -Name 'WINRM*' -ErrorAction Stop | Where-Object { [string]$_.Enabled -eq 'True' })
        # The value is absent on a device with no Group Policy for it.
        $objAuto = Invoke-CimMethod -CimSession $Session -Namespace 'root\cimv2' -ClassName 'StdRegProv' -MethodName 'GetDWORDValue' -Arguments @{ hDefKey = [uint32]2147483650; sSubKeyName = 'SOFTWARE\Policies\Microsoft\Windows\WinRM\Service'; sValueName = 'AllowAutoConfig' } -ErrorAction Stop
        $objRecord = Invoke-WinRmRegistryMethod -Session $Session -Method 'GetStringValue' -Key 'SOFTWARE\DeviceInspector\WinRM' -ValueName 'Snapshot'
        [pscustomobject]@{
            Name             = [string]$objSystem.Name
            DeviceId         = '{0}|{1}' -f $objSystem.Name, $objProduct.UUID
            WindowsDirectory = [string]$objOs.WindowsDirectory
            ServiceState     = [string]$objService.State
            ServiceStartMode = [string]$objService.StartMode
            Listeners        = @($objListener.sNames | Where-Object { $_ })
            FirewallRules    = @($arrRule | ForEach-Object { [string]$_.Name })
            PolicyRefuses    = ($objAuto.ReturnValue -eq 0 -and $objAuto.uValue -eq 0)
            HasRecord        = ($objRecord.ReturnValue -eq 0 -and -not [string]::IsNullOrEmpty($objRecord.sValue))
        }
    }
}

function Wait-WinRmDeviceResult {
    # .SYNOPSIS
    # Waits for the result that the device script writes for one run ID.
    #
    # .DESCRIPTION
    # Returns the result, or $null when the process ended without one or the time ran out.
    # A failed read is tried again until the time is out, because the run goes on.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([object])]
    param (
        [Parameter(Mandatory = $true)][object]$Session,
        [Parameter(Mandatory = $true)][string]$RunId,
        [Parameter(Mandatory = $true)][uint32]$ProcessId,
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds
    )

    process {
        $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
        $intGone = 0
        do {
            try {
                $objValue = Invoke-WinRmRegistryMethod -Session $Session -Method 'GetStringValue' -Key 'SOFTWARE\DeviceInspector\WinRM' -ValueName 'Result'
                if ($objValue.ReturnValue -eq 0 -and $objValue.sValue) {
                    $objResult = $objValue.sValue | ConvertFrom-Json
                    if ($objResult.RunId -eq $RunId) {
                        return $objResult
                    }
                }
                if (@(Get-CimInstance -CimSession $Session -ClassName 'Win32_Process' -Filter ('ProcessId={0}' -f $ProcessId) -ErrorAction Stop).Count -eq 0) {
                    $intGone++
                    if ($intGone -ge 2) {
                        return $null
                    }
                }
            } catch {
                Write-Debug -Message ('Wait-WinRmDeviceResult: {0}' -f $_.Exception.Message)
            }
            Start-Sleep -Seconds 2
        } while ($objWatch.Elapsed.TotalSeconds -lt $TimeoutSeconds)
        return $null
    }
}

function Invoke-WinRmChange {
    # .SYNOPSIS
    # The guards and the run that Enable and Restore share.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidateSet('Enable', 'Restore')][string]$Operation,
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$ExpectedDeviceId = '',
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $strAction = 'Turn on WinRM'
        if ($Operation -eq 'Restore') {
            $strAction = 'Put the earlier WinRM state back'
        }
        $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $hashtableContext = @{ DeviceId = '' }
        $scriptBlockEnd = {
            param([bool]$Succeeded, [string]$Summary)
            $objRecord = New-DeviceInspectorActionRecord -Action $strAction -ComputerName $ComputerName -DryRun $DryRun -Succeeded $Succeeded -Summary $Summary -Steps ([string[]]$listStep.ToArray()) -Detail ([string[]]$listDetail.ToArray()) -Account (Get-DeviceInspectorActionAccount -Credential $Credential)
            $objRecord | Add-Member -NotePropertyName 'DeviceId' -NotePropertyValue $hashtableContext.DeviceId -PassThru
        }

        if (Test-InspectorLocalComputer -ComputerName $ComputerName) {
            return & $scriptBlockEnd $false 'This action is for another device, not for this computer. Nothing changed.'
        }
        if (-not $DryRun -and [string]::IsNullOrEmpty($ExpectedDeviceId)) {
            return & $scriptBlockEnd $false 'Do a dry run first and give its device ID. Nothing changed.'
        }
        $objSession = $null
        try {
            try {
                $objSession = New-WinRmDcomSession -ComputerName $ComputerName -Credential $Credential
                $objState = Read-WinRmDeviceState -Session $objSession
            } catch {
                $listDetail.Add(('Read over DCOM: {0}' -f $_.Exception.Message))
                return & $scriptBlockEnd $false 'Cannot read the device over DCOM. Nothing changed. The action log has the reason.'
            }
            $hashtableContext.DeviceId = $objState.DeviceId
            $objAddress = $null
            if (-not [System.Net.IPAddress]::TryParse($ComputerName, [ref]$objAddress) -and $ComputerName.Split('.')[0] -ne $objState.Name -and
                -not ($objState.Name.Length -eq 15 -and $ComputerName.Split('.')[0].StartsWith($objState.Name, [System.StringComparison]::OrdinalIgnoreCase))) {
                return & $scriptBlockEnd $false ('The computer that answered is {0}, not {1}. Nothing changed.' -f $objState.Name, $ComputerName)
            }
            if (-not [string]::IsNullOrEmpty($ExpectedDeviceId) -and $ExpectedDeviceId -ne $objState.DeviceId) {
                return & $scriptBlockEnd $false 'The device is not the one of the dry run. Nothing changed.'
            }
            $listStep.Add(('WinRM service: {0}, start type {1}.' -f $objState.ServiceState, $objState.ServiceStartMode))
            $listStep.Add(('WinRM listeners: {0}.' -f $(if ($objState.Listeners.Count) { $objState.Listeners -join ', ' } else { 'none' })))
            $listStep.Add(('Enabled WinRM firewall rules: {0}.' -f $(if ($objState.FirewallRules.Count) { $objState.FirewallRules -join ', ' } else { 'none' })))

            if ($Operation -eq 'Enable') {
                if ((Test-DeviceInspectorWinRm -ComputerName $ComputerName).Answers) {
                    return & $scriptBlockEnd $false 'WinRM already answers on the device. Nothing changed.'
                }
                if ($objState.PolicyRefuses) {
                    return & $scriptBlockEnd $false 'Group Policy does not allow WinRM on the device. Nothing changed.'
                }
                if ($objState.ServiceStartMode -eq 'Disabled') {
                    return & $scriptBlockEnd $false 'The WinRM service is disabled on the device. The tool does not change that. Nothing changed.'
                }
                if ($objState.ServiceState -eq 'Running' -and $objState.Listeners.Count -gt 0 -and $objState.FirewallRules.Count -gt 0) {
                    return & $scriptBlockEnd $false 'WinRM is on at the device, but this computer cannot reach it. Look at the network and the firewalls. Nothing changed.'
                }
            } elseif (-not $objState.HasRecord) {
                return & $scriptBlockEnd $false 'The device has no record of an earlier state. Nothing changed.'
            }

            if ($DryRun) {
                if ($Operation -eq 'Enable') {
                    $listStep.Add('Dry run: would write the service, listener, session configuration, firewall and LocalAccountTokenFilterPolicy state to the device.')
                    $listStep.Add('Dry run: would run Enable-PSRemoting -Force on the device.')
                } else {
                    $listStep.Add('Dry run: would put the recorded state back. This ends all remote PowerShell sessions on the device.')
                }
                return & $scriptBlockEnd $true 'Dry run: nothing changed.'
            }

            $guidRun = [guid]::NewGuid()
            try {
                $strCommand = Get-WinRmCommandLine -Operation $Operation -RunId $guidRun -WindowsDirectory $objState.WindowsDirectory
                $objStart = Invoke-CimMethod -CimSession $objSession -ClassName 'Win32_Process' -MethodName 'Create' -Arguments @{ CommandLine = $strCommand } -ErrorAction Stop
            } catch {
                $listDetail.Add(('Start: {0}' -f $_.Exception.Message))
                return & $scriptBlockEnd $false 'The process on the device may not have started. Review the device state before the next step. The action log has the reason.'
            }
            if ($objStart.ReturnValue -ne 0) {
                return & $scriptBlockEnd $false ('The device did not start the process (Win32_Process.Create returned {0}). Nothing changed.' -f $objStart.ReturnValue)
            }
            $objResult = Wait-WinRmDeviceResult -Session $objSession -RunId ([string]$guidRun) -ProcessId $objStart.ProcessId -TimeoutSeconds $TimeoutSeconds
            if ($null -eq $objResult) {
                return & $scriptBlockEnd $false 'The device reported no result, so the outcome is not known. The device keeps the record of the earlier state. Review the device state.'
            }
            foreach ($strStep in @($objResult.Steps)) {
                $listStep.Add([string]$strStep)
            }
            if ($objResult.Error) {
                $listDetail.Add([string]$objResult.Error)
            }
            # The result was read. The key stays only while it holds a record.
            try {
                $null = Invoke-WinRmRegistryMethod -Session $objSession -Method 'DeleteValue' -Key 'SOFTWARE\DeviceInspector\WinRM' -ValueName 'Result'
                if (-not (Read-WinRmDeviceState -Session $objSession).HasRecord) {
                    $null = Invoke-WinRmRegistryMethod -Session $objSession -Method 'DeleteKey' -Key 'SOFTWARE\DeviceInspector\WinRM'
                    $null = Invoke-WinRmRegistryMethod -Session $objSession -Method 'DeleteKey' -Key 'SOFTWARE\DeviceInspector'
                }
            } catch {
                $listDetail.Add(('Clean up of the result: {0}' -f $_.Exception.Message))
            }
            switch ([string]$objResult.Code) {
                'Enabled' {
                    if ((Test-DeviceInspectorWinRm -ComputerName $ComputerName).Answers) {
                        return & $scriptBlockEnd $true 'WinRM is on and answers this computer. The earlier state can be put back.'
                    }
                    return & $scriptBlockEnd $false 'The device turned WinRM on, but it does not answer this computer. The earlier state can be put back.'
                }
                'Restored' { return & $scriptBlockEnd $true 'The earlier WinRM state is back.' }
                'RolledBack' { return & $scriptBlockEnd $false 'WinRM did not turn on. The device has its state from before this run. The action log has the reason.' }
                'RollbackFailed' { return & $scriptBlockEnd $false 'WinRM did not turn on, and the earlier state is not fully back. The device keeps the record. Run the restore.' }
                'NoRecord' { return & $scriptBlockEnd $false 'The device has no record of an earlier state. Nothing changed.' }
                default {
                    if ($Operation -eq 'Restore') {
                        return & $scriptBlockEnd $false 'The restore failed on the device. The earlier state can be partly back. The device keeps the record. The action log has the reason.'
                    }
                    return & $scriptBlockEnd $false 'The run failed on the device. The action log has the reason.'
                }
            }
        } finally {
            if ($null -ne $objSession -and $objSession -is [Microsoft.Management.Infrastructure.CimSession]) {
                Remove-CimSession -CimSession $objSession
            }
        }
    }
}

#endregion Private helpers

#region Public functions

function Test-DeviceInspectorWinRm {
    # .SYNOPSIS
    # Tells if WinRM on a device answers this computer.
    #
    # .DESCRIPTION
    # Sends the Test-WSMan identify request with no credential to HTTP on port 5985, then
    # HTTPS on port 5986: the ports of a listener that Enable-DeviceInspectorWinRm turns on.
    # A port or SSL option of the connection does not change them.
    # It does not prove that an account may open a session. Changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name or address.
    #
    # .EXAMPLE
    # (Test-DeviceInspectorWinRm -ComputerName 'WS01').Answers
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, Answers, Transport, Detail.
    #
    # .NOTES
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName
    )

    process {
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        foreach ($strTransport in 'HTTP', 'HTTPS') {
            try {
                $intPort = if ($strTransport -eq 'HTTPS') { 5986 } else { 5985 }
                $null = Test-WSMan -ComputerName $ComputerName -Port $intPort -UseSSL:($strTransport -eq 'HTTPS') -ErrorAction Stop
                return [pscustomobject]@{ ComputerName = $ComputerName; Answers = $true; Transport = $strTransport; Detail = @() }
            } catch {
                $listDetail.Add(('{0}: {1}' -f $strTransport, $_.Exception.Message))
            }
        }
        [pscustomobject]@{ ComputerName = $ComputerName; Answers = $false; Transport = ''; Detail = @($listDetail) }
    }
}

function Get-DeviceInspectorWinRmState {
    # .SYNOPSIS
    # Reads the WinRM state of a device over DCOM. Changes nothing.
    #
    # .DESCRIPTION
    # Gives the step checks: service, listeners, enabled firewall rules, Group Policy,
    # the record of an earlier state, and whether WinRM answers this computer. Works
    # on a device with no WinRM.
    #
    # .PARAMETER ComputerName
    # The device name or address.
    #
    # .PARAMETER Credential
    # An optional credential for the DCOM connection.
    #
    # .EXAMPLE
    # Get-DeviceInspectorWinRmState -ComputerName 'WS01'
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, Succeeded, DeviceId, ServiceState,
    # ServiceStartMode, Listeners, FirewallRules, PolicyRefuses, HasRecord, Answers, Detail.
    # When the read fails, Succeeded is $false and the state properties are empty.
    #
    # .NOTES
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
        $objSession = $null
        $objState = $null
        $strDetail = ''
        try {
            $objSession = New-WinRmDcomSession -ComputerName $ComputerName -Credential $Credential
            $objState = Read-WinRmDeviceState -Session $objSession
        } catch {
            $strDetail = [string]$_.Exception.Message
        } finally {
            if ($null -ne $objSession -and $objSession -is [Microsoft.Management.Infrastructure.CimSession]) {
                Remove-CimSession -CimSession $objSession
            }
        }
        $objOutput = [ordered]@{ ComputerName = $ComputerName; Succeeded = ($null -ne $objState) }
        foreach ($strName in 'DeviceId', 'ServiceState', 'ServiceStartMode', 'Listeners', 'FirewallRules', 'PolicyRefuses', 'HasRecord') {
            $objOutput[$strName] = $(if ($null -ne $objState) { $objState.$strName } else { $null })
        }
        $objOutput['Answers'] = (Test-DeviceInspectorWinRm -ComputerName $ComputerName).Answers
        $objOutput['Detail'] = $strDetail
        [pscustomobject]$objOutput
    }
}

function Enable-DeviceInspectorWinRm {
    # .SYNOPSIS
    # Turns on WinRM over DCOM on a device that has none.
    #
    # .DESCRIPTION
    # Acts only when WinRM does not answer this computer and the device itself shows
    # that the service does not run, or has no listener, or has no enabled firewall
    # rule. The device records its earlier state, then runs Enable-PSRemoting -Force.
    # When that fails, the device puts the state back. A run needs the DeviceId of a
    # dry run. Restore-DeviceInspectorWinRm puts the earlier state back.
    #
    # .PARAMETER ComputerName
    # The device name or address. Not this computer.
    #
    # .PARAMETER ExpectedDeviceId
    # The DeviceId of the dry run. The run stops when another device answers.
    #
    # .PARAMETER DryRun
    # Read the state and list the steps only.
    #
    # .PARAMETER TimeoutSeconds
    # How long to wait for the result of the device.
    #
    # .PARAMETER Credential
    # An optional credential for the DCOM connection.
    #
    # .EXAMPLE
    # $objCheck = Enable-DeviceInspectorWinRm -ComputerName 'WS01' -DryRun
    # Enable-DeviceInspectorWinRm -ComputerName 'WS01' -ExpectedDeviceId $objCheck.DeviceId
    #
    # .OUTPUTS
    # [pscustomobject] The action record of New-DeviceInspectorActionRecord, plus DeviceId.
    #
    # .NOTES
    # Non-throwing contract: a failure gives Succeeded $false and a Summary.
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[A-Za-z0-9_.|-]{0,100}\z')]
        [string]$ExpectedDeviceId = '',

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [ValidateRange(10, 900)]
        [int]$TimeoutSeconds = 180,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        Invoke-WinRmChange -Operation 'Enable' -ComputerName $ComputerName -ExpectedDeviceId $ExpectedDeviceId -DryRun $DryRun.IsPresent -TimeoutSeconds $TimeoutSeconds -Credential $Credential
    }
}

function Restore-DeviceInspectorWinRm {
    # .SYNOPSIS
    # Puts back the WinRM state that a device had before the tool turned WinRM on.
    #
    # .DESCRIPTION
    # Works over DCOM from the record on the device: service, listeners, session
    # configurations, WinRM service settings, WinRM firewall rules and
    # LocalAccountTokenFilterPolicy. It ends all remote PowerShell sessions on the
    # device. A run needs the DeviceId of a dry run.
    #
    # .PARAMETER ComputerName
    # The device name or address. Not this computer.
    #
    # .PARAMETER ExpectedDeviceId
    # The DeviceId of the dry run.
    #
    # .PARAMETER DryRun
    # Check the device and list the steps only.
    #
    # .PARAMETER TimeoutSeconds
    # How long to wait for the result of the device.
    #
    # .PARAMETER Credential
    # An optional credential for the DCOM connection.
    #
    # .EXAMPLE
    # Restore-DeviceInspectorWinRm -ComputerName 'WS01' -DryRun
    #
    # .OUTPUTS
    # [pscustomobject] The action record of New-DeviceInspectorActionRecord, plus DeviceId.
    #
    # .NOTES
    # Non-throwing contract: a failure gives Succeeded $false and a Summary.
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[A-Za-z0-9_.|-]{0,100}\z')]
        [string]$ExpectedDeviceId = '',

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [ValidateRange(10, 900)]
        [int]$TimeoutSeconds = 180,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        Invoke-WinRmChange -Operation 'Restore' -ComputerName $ComputerName -ExpectedDeviceId $ExpectedDeviceId -DryRun $DryRun.IsPresent -TimeoutSeconds $TimeoutSeconds -Credential $Credential
    }
}

#endregion Public functions
