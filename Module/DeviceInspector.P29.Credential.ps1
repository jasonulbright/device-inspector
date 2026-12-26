Set-StrictMode -Version Latest

# Alternate credentials for the SMS Provider and for every device connection. Dot-source this
# file in the module before the files that connect. One credential lives in memory only. It is
# never written to a file, to the settings, to a log or to the screen. Every connection point of
# the module asks Resolve-InspectorCredential for the credential, so the window and the command
# line script use the same code path: an explicit Credential parameter wins, and the credential
# of the session is the default.
#
# The state sits in the application domain, not in a script variable. A runspace that imports the
# module again, and every background runspace of the window, therefore sees the same credential
# and the same list of refused targets.

#region Private helpers

$script:strCredentialStateKey = 'DeviceInspector.CredentialState.2026.12.21'

function Get-InspectorCredentialState {
    # .SYNOPSIS
    # Returns the shared state of the session credential.
    #
    # .DESCRIPTION
    # The state is a synchronized hashtable in the application domain. Keys: Credential (the
    # credential or $null), Refused (a synchronized hashtable of targets that refused the
    # credential), Shares (a list of the share sessions that were opened) and Version (a number
    # that grows with each change).
    #
    # .EXAMPLE
    # $hashtableState = Get-InspectorCredentialState
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [hashtable]
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([hashtable])]
    param ()

    process {
        $objDomain = [System.AppDomain]::CurrentDomain
        $objState = $objDomain.GetData($script:strCredentialStateKey)
        if ($null -eq $objState) {
            [System.Threading.Monitor]::Enter($objDomain)
            try {
                $objState = $objDomain.GetData($script:strCredentialStateKey)
                if ($null -eq $objState) {
                    $objState = [hashtable]::Synchronized(@{
                            Credential = $null
                            Refused    = [hashtable]::Synchronized(@{})
                            Shares     = [System.Collections.ArrayList]::Synchronized((New-Object -TypeName 'System.Collections.ArrayList'))
                            Version    = 0
                        })
                    $objDomain.SetData($script:strCredentialStateKey, $objState)
                }
            } finally {
                [System.Threading.Monitor]::Exit($objDomain)
            }
        }
        $objState
    }
}

function Step-InspectorCredentialVersion {
    # .SYNOPSIS
    # Adds one to the version number of the credential state.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([void])]
    param ([Parameter(Mandatory = $true)][hashtable]$State)

    process {
        [System.Threading.Monitor]::Enter($State.SyncRoot)
        try {
            $State['Version'] = [int]$State['Version'] + 1
        } finally {
            [System.Threading.Monitor]::Exit($State.SyncRoot)
        }
    }
}

function Get-InspectorCredentialTargetKey {
    # .SYNOPSIS
    # Returns the key of a target in the list of refused targets.
    #
    # .DESCRIPTION
    # The key is the short name in lower case, or the IP address. The full name and the short
    # name of a computer are one target.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][AllowEmptyString()][string]$ComputerName)

    process {
        $strName = $ComputerName.Trim().TrimEnd('.').ToLowerInvariant()
        $objAddress = $null
        if ([System.Net.IPAddress]::TryParse($strName, [ref]$objAddress)) {
            return $strName
        }
        $strName.Split('.')[0]
    }
}

function Test-InspectorLogonFailureText {
    # .SYNOPSIS
    # Tells if the text of an error says that Windows refused the account.
    #
    # .DESCRIPTION
    # Matches the texts and the codes of a refused logon over WinRM, CIM, DCOM and the SMS
    # Provider: access denied, a wrong user name or password, a logon failure and a locked or
    # disabled account.
    #
    # .PARAMETER Text
    # The error text.
    #
    # .EXAMPLE
    # Test-InspectorLogonFailureText -Text 'Access is denied.'
    #
    # # Returns $true.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([bool])]
    param ([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)

    process {
        $arrPattern = @(
            'access is denied'
            'access denied'
            'logon failure'
            'logon attempt failed'
            'user name or password is incorrect'
            'unknown user name or bad password'
            'password is not correct'
            'account is currently disabled'
            'account has been locked'
            'account is locked'
            'account has expired'
            'currently locked out'
            'password has expired'
            'password must be changed'
            'account restrictions'
            'logon hours'
            '0x8007052a'
            '0x80070773'
            '0x80070531'
            '0x80070530'
            '0x80070005'
            '0x8007052e'
            '0x80070775'
            '0x80070533'
            'WBEM_E_ACCESS_DENIED'
            'AccessDenied'
        )
        foreach ($strPattern in $arrPattern) {
            if ($Text.IndexOf($strPattern, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                return $true
            }
        }
        $false
    }
}

function Get-InspectorErrorText {
    # .SYNOPSIS
    # Joins the texts of an error record, its exception chain and its error ID.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][AllowNull()][object]$ErrorRecord)

    process {
        $listText = New-Object -TypeName 'System.Collections.Generic.List[string]'
        if ($null -eq $ErrorRecord) {
            return ''
        }
        $objException = $null
        if ($ErrorRecord -is [System.Management.Automation.ErrorRecord]) {
            $listText.Add([string]$ErrorRecord.FullyQualifiedErrorId)
            $objException = $ErrorRecord.Exception
        } elseif ($ErrorRecord -is [System.Exception]) {
            $objException = $ErrorRecord
        } else {
            $listText.Add([string]$ErrorRecord)
        }
        $intDepth = 0
        while ($null -ne $objException -and $intDepth -lt 6) {
            $listText.Add([string]$objException.Message)
            if ($objException -is [System.UnauthorizedAccessException]) {
                $listText.Add('access denied')
            }
            $objException = $objException.InnerException
            $intDepth++
        }
        $listText -join ' '
    }
}

function New-InspectorRefusedException {
    # .SYNOPSIS
    # Makes the exception that says Windows refused the credential on one target.
    #
    # .DESCRIPTION
    # The message is a fixed text with the account name and the target. It holds no password and
    # no text of the device. The raw text of the first failure is in the Data item RawText. The
    # Data item CredentialRefused is $true.
    #
    # .PARAMETER ComputerName
    # The target: a device or the SMS Provider.
    #
    # .PARAMETER Credential
    # The credential that was refused.
    #
    # .PARAMETER RawText
    # The text of the first failure, for the log.
    #
    # .EXAMPLE
    # throw (New-InspectorRefusedException -ComputerName 'WS01' -Credential $objCredential)
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([System.InvalidOperationException])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][System.Management.Automation.PSCredential]$Credential,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$RawText = ''
    )

    process {
        $strMessage = 'Windows refused the account {0} on {1}. Device Inspector made one attempt and makes no other attempt with this account on {1}, so the account does not lock out. Check the user name, the password and the rights of the account, then set the alternate credentials again.' -f $Credential.UserName, $ComputerName
        $exceptionRefused = New-Object -TypeName 'System.InvalidOperationException' -ArgumentList $strMessage
        $exceptionRefused.Data['CredentialRefused'] = $true
        $exceptionRefused.Data['RawText'] = $RawText
        $exceptionRefused
    }
}

function Resolve-InspectorCredential {
    # .SYNOPSIS
    # Returns the credential that a connection must use.
    #
    # .DESCRIPTION
    # An explicit credential wins. With none, the function returns the credential of the
    # session, or $null when the session has none and the signed-in account applies. When the
    # credential already failed on the target, the function throws the exception of
    # New-InspectorRefusedException and the caller makes no attempt.
    #
    # .PARAMETER ComputerName
    # The target of the connection.
    #
    # .PARAMETER Credential
    # The credential that the caller got. $null means none.
    #
    # .EXAMPLE
    # $objCredential = Resolve-InspectorCredential -ComputerName 'WS01' -Credential $null
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [System.Management.Automation.PSCredential] or $null.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([System.Management.Automation.PSCredential])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$ComputerName,
        [Parameter(Mandatory = $false)][AllowNull()][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $objState = Get-InspectorCredentialState
        $objUse = $Credential
        if ($null -eq $objUse) {
            $objUse = $objState['Credential']
        }
        if ($null -eq $objUse) {
            return $null
        }
        $strKey = '{0}|{1}' -f (Get-InspectorCredentialTargetKey -ComputerName $ComputerName), $objUse.UserName.ToLowerInvariant()
        if ($objState['Refused'].ContainsKey($strKey)) {
            throw (New-InspectorRefusedException -ComputerName $ComputerName -Credential $objUse -RawText ([string]$objState['Refused'][$strKey]))
        }
        $objUse
    }
}

function Register-InspectorCredentialFailure {
    # .SYNOPSIS
    # Records a refused credential and returns the exception for it.
    #
    # .DESCRIPTION
    # When the error says that Windows refused the account, the function records the target. No
    # later connection of this account to the target is tried. The function returns the exception
    # of New-InspectorRefusedException. For any other error, or with no credential, it returns
    # $null and records nothing.
    #
    # .PARAMETER ComputerName
    # The target of the failed connection.
    #
    # .PARAMETER Credential
    # The credential that the connection used. $null means the signed-in account.
    #
    # .PARAMETER ErrorRecord
    # The error record, the exception or the text of the failure.
    #
    # .EXAMPLE
    # $exceptionRefused = Register-InspectorCredentialFailure -ComputerName 'WS01' -Credential $objCredential -ErrorRecord $_
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [System.Exception] or $null.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([System.Exception])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$ComputerName,
        [Parameter(Mandatory = $false)][AllowNull()][System.Management.Automation.PSCredential]$Credential,
        [Parameter(Mandatory = $true)][AllowNull()][object]$ErrorRecord
    )

    process {
        if ($null -eq $Credential) {
            return $null
        }
        if ($ErrorRecord -is [System.Exception] -and $ErrorRecord.Data.Contains('CredentialRefused')) {
            return $ErrorRecord
        }
        if ($ErrorRecord -is [System.Management.Automation.ErrorRecord] -and $ErrorRecord.Exception.Data.Contains('CredentialRefused')) {
            return $ErrorRecord.Exception
        }
        # An error that the device script raised comes back as a remote exception. It is not a logon failure.
        if ($ErrorRecord -is [System.Management.Automation.RemoteException]) {
            return $null
        }
        if ($ErrorRecord -is [System.Management.Automation.ErrorRecord] -and $ErrorRecord.Exception -is [System.Management.Automation.RemoteException]) {
            return $null
        }
        $strText = Get-InspectorErrorText -ErrorRecord $ErrorRecord
        if (-not (Test-InspectorLogonFailureText -Text $strText)) {
            return $null
        }
        $objState = Get-InspectorCredentialState
        $strKey = '{0}|{1}' -f (Get-InspectorCredentialTargetKey -ComputerName $ComputerName), $Credential.UserName.ToLowerInvariant()
        $objState['Refused'][$strKey] = $strText
        Step-InspectorCredentialVersion -State $objState
        New-InspectorRefusedException -ComputerName $ComputerName -Credential $Credential -RawText $strText
    }
}

function Invoke-InspectorRemoteCommand {
    # .SYNOPSIS
    # Runs Invoke-Command on a device with the credential of the connection.
    #
    # .DESCRIPTION
    # The only place where the module calls Invoke-Command for a device. The argument table is the
    # table of the caller. The function adds the credential of Resolve-InspectorCredential, makes
    # no attempt when the account already failed on the device, and turns a refused logon into
    # the exception of New-InspectorRefusedException. For a job (AsJob) the logon failure shows
    # when the job ends, so the caller of the job registers it with Register-InspectorCredentialFailure.
    #
    # .PARAMETER Argument
    # The parameters of Invoke-Command. ComputerName is required.
    #
    # .EXAMPLE
    # $objRaw = Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' }
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [object] The output of Invoke-Command.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([object])]
    param ([Parameter(Mandatory = $true)][hashtable]$Argument)

    process {
        $hashtableCall = $Argument.Clone()
        $strTarget = [string]$hashtableCall['ComputerName']
        $objGiven = $null
        if ($hashtableCall.ContainsKey('Credential')) {
            $objGiven = $hashtableCall['Credential']
        }
        $objCredential = Resolve-InspectorCredential -ComputerName $strTarget -Credential $objGiven
        if ($null -ne $objCredential) {
            $hashtableCall['Credential'] = $objCredential
        } else {
            $hashtableCall.Remove('Credential')
        }
        try {
            Invoke-Command @hashtableCall
        } catch {
            $exceptionRefused = Register-InspectorCredentialFailure -ComputerName $strTarget -Credential $objCredential -ErrorRecord $_
            if ($null -ne $exceptionRefused) {
                throw $exceptionRefused
            }
            throw
        }
    }
}

function Test-InspectorCredentialJob {
    # .SYNOPSIS
    # Registers a logon failure of a finished job and returns the refusal exception.
    #
    # .DESCRIPTION
    # A job that Invoke-Command started with AsJob reports a refused logon only when it ends. The
    # function reads the state reason of the job and its child jobs. It returns $null when the job
    # did not fail on a logon.
    #
    # .PARAMETER Job
    # The job.
    #
    # .PARAMETER ComputerName
    # The target of the job. Optional: the location of a child job is the default.
    #
    # .PARAMETER Credential
    # The credential of the job. $null means the signed-in account.
    #
    # .EXAMPLE
    # $exceptionRefused = Test-InspectorCredentialJob -Job $objJob -ComputerName 'WS01' -Credential $null
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([System.Exception])]
    param (
        [Parameter(Mandatory = $true)][AllowNull()][object]$Job,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$ComputerName = '',
        [Parameter(Mandatory = $false)][AllowNull()][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $objUse = Resolve-InspectorJobCredential -Credential $Credential
        if ($null -eq $Job -or $null -eq $objUse) {
            return $null
        }
        $arrJob = @($Job) + @($Job.ChildJobs)
        foreach ($objItem in $arrJob) {
            if ($null -eq $objItem -or $objItem.State -ne 'Failed') {
                continue
            }
            $objReason = $null
            if ($null -ne $objItem.JobStateInfo -and $null -ne $objItem.JobStateInfo.Reason) {
                $objReason = $objItem.JobStateInfo.Reason
            }
            $strTarget = $ComputerName
            if (-not $strTarget -and $null -ne $objItem.PSObject.Properties['Location'] -and $objItem.Location) {
                $strTarget = [string]$objItem.Location
            }
            if (-not $strTarget) {
                continue
            }
            $exceptionRefused = Register-InspectorCredentialFailure -ComputerName $strTarget -Credential $objUse -ErrorRecord $objReason
            if ($null -ne $exceptionRefused) {
                return $exceptionRefused
            }
        }
        $null
    }
}

function Resolve-InspectorJobCredential {
    # .SYNOPSIS
    # Returns the explicit credential or the credential of the session, with no target check.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([System.Management.Automation.PSCredential])]
    param ([Parameter(Mandatory = $false)][AllowNull()][System.Management.Automation.PSCredential]$Credential)

    process {
        if ($null -ne $Credential) {
            return $Credential
        }
        (Get-InspectorCredentialState)['Credential']
    }
}

function Split-InspectorUserName {
    # .SYNOPSIS
    # Splits a user name into the user and the domain for a process logon.
    #
    # .DESCRIPTION
    # DOMAIN\user gives the domain and the user. user@domain gives the whole name as the user and
    # no domain. A bare name gives the domain '.'.
    #
    # .PARAMETER UserName
    # The user name of a credential.
    #
    # .EXAMPLE
    # Split-InspectorUserName -UserName 'CONTOSO\alt.user'
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][string]$UserName)

    process {
        if ($UserName.Contains('\')) {
            $arrPart = $UserName.Split([char]'\', 2)
            return [pscustomobject]@{ User = $arrPart[1]; Domain = $arrPart[0] }
        }
        if ($UserName.Contains('@')) {
            return [pscustomobject]@{ User = $UserName; Domain = $null }
        }
        [pscustomobject]@{ User = $UserName; Domain = '.' }
    }
}

function Add-InspectorNetworkLogonType {
    # .SYNOPSIS
    # Adds the type that starts a process with network credentials only.
    #
    # .DESCRIPTION
    # The type calls CreateProcessWithLogonW with the flag LOGON_NETCREDENTIALS_ONLY, which is
    # what runas /netonly does. The program runs as the signed-in user. Only its network
    # connections use the alternate account. The password goes from the secure string of the
    # credential to unmanaged memory and is cleared at once.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([void])]
    param ()

    process {
        if ($null -ne ('DeviceInspectorNetworkLogon' -as [type])) {
            return
        }
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Security;

public static class DeviceInspectorNetworkLogon
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct STARTUPINFO
    {
        public int cb;
        public string lpReserved;
        public string lpDesktop;
        public string lpTitle;
        public int dwX;
        public int dwY;
        public int dwXSize;
        public int dwYSize;
        public int dwXCountChars;
        public int dwYCountChars;
        public int dwFillAttribute;
        public int dwFlags;
        public short wShowWindow;
        public short cbReserved2;
        public IntPtr lpReserved2;
        public IntPtr hStdInput;
        public IntPtr hStdOutput;
        public IntPtr hStdError;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PROCESS_INFORMATION
    {
        public IntPtr hProcess;
        public IntPtr hThread;
        public int dwProcessId;
        public int dwThreadId;
    }

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CreateProcessWithLogonW(string lpUsername, string lpDomain, IntPtr lpPassword, int dwLogonFlags, string lpApplicationName, string lpCommandLine, int dwCreationFlags, IntPtr lpEnvironment, string lpCurrentDirectory, ref STARTUPINFO lpStartupInfo, out PROCESS_INFORMATION lpProcessInformation);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);

    public static int Start(string user, string domain, SecureString password, string application, string commandLine, string directory)
    {
        IntPtr unmanagedPassword = Marshal.SecureStringToGlobalAllocUnicode(password);
        try
        {
            STARTUPINFO startup = new STARTUPINFO();
            startup.cb = Marshal.SizeOf(typeof(STARTUPINFO));
            PROCESS_INFORMATION info;
            // 2 is LOGON_NETCREDENTIALS_ONLY. 0x400 is CREATE_UNICODE_ENVIRONMENT.
            bool started = CreateProcessWithLogonW(user, domain, unmanagedPassword, 2, application, commandLine, 0x400, IntPtr.Zero, directory, ref startup, out info);
            if (!started)
            {
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            }
            CloseHandle(info.hThread);
            CloseHandle(info.hProcess);
            return info.dwProcessId;
        }
        finally
        {
            Marshal.ZeroFreeGlobalAllocUnicode(unmanagedPassword);
        }
    }
}
'@
    }
}

function Start-InspectorProcess {
    # .SYNOPSIS
    # Starts a program on this computer. With a session credential it starts with network credentials only.
    #
    # .DESCRIPTION
    # Without a credential the function calls Start-Process. With the credential of the session it
    # starts the program as the signed-in user, with the alternate account for network
    # connections only (like runas /netonly). The window of the program shows whether the connection
    # succeeds, because Windows does not check the account at the start. The function never
    # passes the password on a command line.
    #
    # .PARAMETER FilePath
    # The full path of the program.
    #
    # .PARAMETER ArgumentList
    # The arguments, as Start-Process takes them.
    #
    # .PARAMETER WorkingDirectory
    # Optional. The folder of the new process.
    #
    # .PARAMETER SignedIn
    # Start the program with the signed-in account even when the session has a credential. File
    # Explorer uses it: the program hands the folder to the running shell.
    #
    # .PARAMETER ComputerName
    # Optional. The device that the program connects to. When the session account already failed on
    # this device, the function throws the refusal and starts nothing, so the account makes no
    # new attempt there.
    #
    # .EXAMPLE
    # $objProcess = Start-InspectorProcess -FilePath 'C:\Windows\System32\notepad.exe'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [System.Diagnostics.Process]
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([System.Diagnostics.Process])]
    param (
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $false)][AllowEmptyCollection()][string[]]$ArgumentList = @(),
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$WorkingDirectory = '',
        [Parameter(Mandatory = $false)][switch]$SignedIn,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$ComputerName = ''
    )

    process {
        $objCredential = (Get-InspectorCredentialState)['Credential']
        if (-not $SignedIn.IsPresent -and $null -ne $objCredential -and $ComputerName) {
            # Throws the refusal when the account failed on the device before.
            $null = Resolve-InspectorCredential -ComputerName $ComputerName -Credential $null
        }
        if ($SignedIn.IsPresent -or $null -eq $objCredential) {
            $hashtableStart = @{ FilePath = $FilePath; PassThru = $true; ErrorAction = 'Stop' }
            if (@($ArgumentList).Count -gt 0) {
                $hashtableStart['ArgumentList'] = $ArgumentList
            }
            if ($WorkingDirectory) {
                $hashtableStart['WorkingDirectory'] = $WorkingDirectory
            }
            return (Start-Process @hashtableStart)
        }
        Add-InspectorNetworkLogonType
        $objName = Split-InspectorUserName -UserName $objCredential.UserName
        $strCommand = '"{0}"' -f $FilePath
        if (@($ArgumentList).Count -gt 0) {
            $strCommand = '{0} {1}' -f $strCommand, (@($ArgumentList) -join ' ')
        }
        $strDirectory = $WorkingDirectory
        if (-not $strDirectory) {
            $strDirectory = [System.IO.Path]::GetDirectoryName($FilePath)
        }
        $intId = [DeviceInspectorNetworkLogon]::Start($objName.User, $objName.Domain, $objCredential.Password, $FilePath, $strCommand, $strDirectory)
        [System.Diagnostics.Process]::GetProcessById($intId)
    }
}

#endregion Private helpers

#region Public functions

function Set-DeviceInspectorSessionCredential {
    # .SYNOPSIS
    # Sets the alternate credential of this session.
    #
    # .DESCRIPTION
    # Every connection of Device Inspector to the SMS Provider and to a device uses this
    # credential until Clear-DeviceInspectorSessionCredential runs. The credential stays in
    # memory. It is never written to a file, to the settings or to a log, and no function prints
    # it. A new credential clears the list of targets that refused the earlier one. A command line
    # script passes the Credential parameter of its functions instead.
    #
    # .PARAMETER Credential
    # The credential, for example from Get-Credential.
    #
    # .EXAMPLE
    # Set-DeviceInspectorSessionCredential -Credential (Get-Credential)
    #
    # # The account name shows in Get-DeviceInspectorSessionAccount.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See Get-DeviceInspectorSessionAccount.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261221.0
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Sets one in-memory value of the session. It changes no file and no setting.')]
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][System.Management.Automation.PSCredential]$Credential)

    process {
        if ([string]::IsNullOrWhiteSpace($Credential.UserName)) {
            throw 'The credential has no user name.'
        }
        $objState = Get-InspectorCredentialState
        Disconnect-InspectorSessionShare -State $objState
        $objState['Credential'] = $Credential
        $objState['Refused'].Clear()
        Step-InspectorCredentialVersion -State $objState
        Get-DeviceInspectorSessionAccount
    }
}

function Clear-DeviceInspectorSessionCredential {
    # .SYNOPSIS
    # Removes the alternate credential of this session.
    #
    # .DESCRIPTION
    # After the call the signed-in account applies to every connection. The function also removes
    # the list of refused targets and closes the share sessions that Device Inspector opened with
    # the credential.
    #
    # .EXAMPLE
    # Clear-DeviceInspectorSessionCredential
    #
    # # Get-DeviceInspectorSessionAccount shows the signed-in account.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See Get-DeviceInspectorSessionAccount.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261221.0
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Clears one in-memory value of the session. It changes no file and no setting.')]
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ()

    process {
        $objState = Get-InspectorCredentialState
        Disconnect-InspectorSessionShare -State $objState
        $objState['Credential'] = $null
        $objState['Refused'].Clear()
        Step-InspectorCredentialVersion -State $objState
        Get-DeviceInspectorSessionAccount
    }
}

function Get-DeviceInspectorSessionAccount {
    # .SYNOPSIS
    # Returns the account that Device Inspector uses for its connections.
    #
    # .DESCRIPTION
    # Mode is Alternate when a credential is set, and Signed-In when the signed-in account
    # applies. Account is the user name. Refused lists the targets that refused the credential:
    # no other attempt is made on them. Version grows with each change, so a window can tell
    # that its display is old. The result never holds the password.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorSessionAccount).Account
    #
    # # The signed-in account, or the account of the alternate credential.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Mode, Account, Refused (string[]), Version (int).
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ()

    process {
        $objState = Get-InspectorCredentialState
        $objCredential = $objState['Credential']
        $strMode = 'Signed-In'
        $strAccount = '{0}\{1}' -f [System.Environment]::UserDomainName, [System.Environment]::UserName
        $arrRefused = @()
        if ($null -ne $objCredential) {
            $strMode = 'Alternate'
            $strAccount = [string]$objCredential.UserName
            $arrKey = @()
            [System.Threading.Monitor]::Enter($objState['Refused'].SyncRoot)
            try { $arrKey = @($objState['Refused'].Keys) } finally { [System.Threading.Monitor]::Exit($objState['Refused'].SyncRoot) }
            $arrRefused = @($arrKey | ForEach-Object { ([string]$_).Split('|')[0] } | Sort-Object -Unique)
        }
        [pscustomobject]@{
            Mode    = $strMode
            Account = $strAccount
            Refused = [string[]]$arrRefused
            Version = [int]$objState['Version']
        }
    }
}

function Get-DeviceInspectorActionAccount {
    # .SYNOPSIS
    # Returns the account that performs an action.
    #
    # .DESCRIPTION
    # The action log and the confirmations name this account. It is the explicit credential, else the
    # alternate credential of the session, else the signed-in account. Some actions use the signed-in
    # account also when a credential applies: an action on the files or the programs of this computer,
    # an Intel AMT tool, a tool or a folder of this computer, a local catalog action, and a change of
    # the site when the SMS Provider is this computer. Resource Explorer and Status Message Viewer
    # connect to the SMS Provider, so the SMS Provider decides for them. The Remote Control viewer
    # connects to the device and to the SMS Provider. A remote console that gets a user name uses
    # that account. The result never holds a password.
    #
    # .PARAMETER Function
    # The function that does the action. Without it, the account of a connection applies.
    #
    # .PARAMETER ComputerName
    # The target of the action.
    #
    # .PARAMETER Parameter
    # The parameters of the action that change the answer: SiteServer, Name, UserName, ActionId or
    # RunsOn.
    #
    # .PARAMETER Credential
    # The explicit credential of the action. $null means none.
    #
    # .EXAMPLE
    # Get-DeviceInspectorActionAccount -Function 'Invoke-DeviceInspectorPolicyUpdate' -ComputerName 'WS01'
    #
    # # The alternate account when one is set, else the signed-in account.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The account name.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.1.20261226.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$Function = '',
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$ComputerName = '',
        [Parameter(Mandatory = $false)][hashtable]$Parameter = @{},
        [Parameter(Mandatory = $false)][AllowNull()][System.Management.Automation.PSCredential]$Credential
    )

    process {
        # The console asks for the password of this account itself, with or without a session credential.
        if ($Function -eq 'Open-DeviceInspectorRemoteConsole' -and $Parameter['UserName']) {
            return [string]$Parameter['UserName']
        }
        $objCredential = Resolve-InspectorJobCredential -Credential $Credential
        if ($null -ne $objCredential) {
            $boolSignedIn = switch ($Function) {
                { $_ -in 'Install-DeviceInspectorUpdate', 'Invoke-DeviceInspectorPagePackInstall', 'Export-DeviceInspectorWorkstationReport', 'Copy-DeviceInspectorWorkstationReport' } { $true; break }
                # These start on this computer with the alternate account for network connections only.
                'Start-DeviceInspectorTool' {
                    if ([string]$Parameter['Name'] -in 'ResourceExplorer', 'StatusMessageViewer') {
                        Test-InspectorLocalComputer -ComputerName ([string]$Parameter['SiteServer'])
                    } else {
                        ([string]$Parameter['Name'] -like 'Amt*') -or (Test-InspectorLocalComputer -ComputerName $ComputerName)
                    }
                    break
                }
                'Start-DeviceInspectorRemoteControl' {
                    # The viewer gets the SMS Provider too, so both computers must be this one.
                    (Test-InspectorLocalComputer -ComputerName $ComputerName) -and
                    ((-not $Parameter['SiteServer']) -or (Test-InspectorLocalComputer -ComputerName ([string]$Parameter['SiteServer'])))
                    break
                }
                { $_ -in 'Open-DeviceInspectorFolder', 'Open-DeviceInspectorRemoteConsole' } {
                    Test-InspectorLocalComputer -ComputerName $ComputerName
                    break
                }
                { $_ -in 'Invoke-DeviceInspectorCollectionChange', 'Invoke-DeviceInspectorCollectionBatch', 'Invoke-DeviceInspectorPageCollectionBatch', 'Set-DeviceInspectorReimageMark', 'Invoke-DeviceInspectorPageReimageMark', 'Remove-DeviceInspectorSiteDevice', 'Invoke-DeviceInspectorUserApplicationRequest' } {
                    # Windows refuses a credential for a connection to this computer.
                    Test-InspectorLocalComputer -ComputerName ([string]$Parameter['SiteServer'])
                    break
                }
                { $_ -in 'Invoke-DeviceInspectorCatalogAction', 'Invoke-DeviceInspectorPageCatalogAction' } {
                    $strRunsOn = [string]$Parameter['RunsOn']
                    if (-not $strRunsOn -and $Parameter['ActionId']) {
                        $strRunsOn = [string](@((Get-DeviceInspectorCatalogSource).Actions | Where-Object { $_.Id -ceq [string]$Parameter['ActionId'] }) | Select-Object -First 1 -ExpandProperty 'RunsOn')
                    }
                    (-not $ComputerName) -or $strRunsOn -eq 'Local'
                    break
                }
                default { $false }
            }
            if (-not $boolSignedIn) {
                return [string]$objCredential.UserName
            }
        }
        '{0}\{1}' -f [System.Environment]::UserDomainName, [System.Environment]::UserName
    }
}

#endregion Public functions

#region Share sessions

function Disconnect-InspectorSessionShare {
    # .SYNOPSIS
    # Closes the share sessions that Device Inspector opened with the session credential.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([void])]
    param ([Parameter(Mandatory = $true)][hashtable]$State)

    process {
        $arrShare = @($State['Shares'].ToArray())
        $State['Shares'].Clear()
        foreach ($strShare in $arrShare) {
            [void](Disconnect-DeviceInspectorShare -RemotePath ([string]$strShare))
        }
    }
}

function Register-InspectorSessionShare {
    # .SYNOPSIS
    # Remembers a share session, so that clearing the credential closes it.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([void])]
    param ([Parameter(Mandatory = $true)][string]$RemotePath)

    process {
        $objState = Get-InspectorCredentialState
        if (-not $objState['Shares'].Contains($RemotePath)) {
            [void]$objState['Shares'].Add($RemotePath)
        }
    }
}

function Open-InspectorSessionShare {
    # .SYNOPSIS
    # Opens a share session to a device with the session credential, for folder access.
    #
    # .DESCRIPTION
    # With no session credential the function does nothing, and the signed-in account reaches the
    # administrative shares. With one, it opens the IPC$ session of Connect-DeviceInspectorShare, so that
    # File Explorer and the folder checks use the alternate account for this device. It makes no
    # attempt after a refusal. It returns an empty text on success and the message on a failure.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .EXAMPLE
    # $strProblem = Open-InspectorSessionShare -ComputerName 'WS01'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] An empty text, or the message of a failed session.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261221.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][string]$ComputerName)

    process {
        if (Test-InspectorLocalComputer -ComputerName $ComputerName) {
            return ''
        }
        try {
            $objCredential = Resolve-InspectorCredential -ComputerName $ComputerName -Credential $null
        } catch {
            return [string]$_.Exception.Message
        }
        if ($null -eq $objCredential) {
            return ''
        }
        $objShare = Connect-DeviceInspectorShare -ComputerName $ComputerName -Credential $objCredential
        if ($objShare.Succeeded) {
            return ''
        }
        $exceptionRefused = Register-InspectorCredentialFailure -ComputerName $ComputerName -Credential $objCredential -ErrorRecord ([string]$objShare.Detail)
        if ($null -ne $exceptionRefused) {
            return [string]$exceptionRefused.Message
        }
        [string]$objShare.Message
    }
}

#endregion Share sessions
