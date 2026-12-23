Set-StrictMode -Version Latest

# Installs a catalog package on a device with the RuckZuck command line client, RZGet.exe, that an
# administrator put on that device. Dot-source this file in the module after DeviceInspectorActions.ps1:
# it uses New-DeviceInspectorActionRecord and Invoke-ActionOnDevice. This tool never downloads RZGet.exe,
# never reads a package script from the service and never runs service text. The device runs the client,
# which talks to the service itself. The tool sends the application name, the vendor and the version
# to the client and nothing else. No secret and no device data goes into the command line. A client
# without a valid Authenticode signature is refused.

#region Remote script blocks

# Runs on the device. Finds the client, checks its signature and runs the install.
$script:scriptBlockRuckZuckInstall = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$ProductName,
        [Parameter(Mandatory = $false)][string]$Manufacturer = '',
        [Parameter(Mandatory = $false)][string]$ProductVersion = '',
        [Parameter(Mandatory = $false)][int]$TimeoutSecond = 1800
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strTemp = ''
    try {
        # A value that ends in a backslash would turn the closing quote of the argument into a literal quote.
        $strPattern = '^[^"\x00-\x1F]{0,128}(?<!\\)\z'
        if ($ProductName -notmatch '^[^"\x00-\x1F]{1,128}(?<!\\)\z' -or $Manufacturer -notmatch $strPattern -or $ProductVersion -notmatch $strPattern) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'A name, a vendor or a version has a character that is not allowed. Nothing ran.'; Steps = @($listStep); Detail = @() }
        }
        $strProgram = ''
        $arrCandidate = @()
        foreach ($strRoot in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
            if ($strRoot) {
                $arrCandidate += Join-Path -Path $strRoot -ChildPath 'RuckZuck\RZGet.exe'
                $arrCandidate += Join-Path -Path $strRoot -ChildPath 'RZGet\RZGet.exe'
            }
        }
        foreach ($strCandidate in $arrCandidate) {
            if (Test-Path -LiteralPath $strCandidate -PathType Leaf) { $strProgram = $strCandidate; break }
        }
        if (-not $strProgram) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'RZGet.exe of RuckZuck is not on the device. Put it in the RuckZuck folder of Program Files. Nothing ran.'; Steps = @($listStep); Detail = @() }
        }
        $objSignature = Get-AuthenticodeSignature -LiteralPath $strProgram
        if ($objSignature.Status -ne 'Valid') {
            $listDetail.Add(('Signature of {0}: {1}' -f $strProgram, $objSignature.Status))
            return [pscustomobject]@{ Succeeded = $false; Summary = 'RZGet.exe on the device has no valid signature. Nothing ran.'; Steps = @($listStep); Detail = @($listDetail) }
        }
        $listStep.Add(('Found {0}, signed by {1}.' -f $strProgram, $objSignature.SignerCertificate.Subject))
        $strArgument = 'install --name "{0}"' -f $ProductName
        if ($Manufacturer) { $strArgument = '{0} --vendor "{1}"' -f $strArgument, $Manufacturer }
        if ($ProductVersion) { $strArgument = '{0} --version "{1}"' -f $strArgument, $ProductVersion }
        if ($DryRun) {
            $listStep.Add(('Dry run: would start "{0}" {1}.' -f $strProgram, $strArgument))
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the client is on the device and signed. Nothing was installed.'; Steps = @($listStep); Detail = @() }
        }
        $strTemp = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('rzget-{0}.txt' -f [guid]::NewGuid().ToString('N'))
        $objProcess = Start-Process -FilePath $strProgram -ArgumentList $strArgument -WindowStyle Hidden -PassThru -RedirectStandardOutput $strTemp
        $null = $objProcess.Handle
        $listStep.Add(('Started the client, process {0}.' -f $objProcess.Id))
        if (-not $objProcess.WaitForExit($TimeoutSecond * 1000)) {
            $objProcess.Kill()
            return [pscustomobject]@{ Succeeded = $false; Summary = ('The client did not end within {0} seconds. The process was stopped.' -f $TimeoutSecond); Steps = @($listStep); Detail = @() }
        }
        $intExit = $objProcess.ExitCode
        if (Test-Path -LiteralPath $strTemp -PathType Leaf) {
            $strTail = (@(Get-Content -LiteralPath $strTemp -Tail 20) -join ' | ')
            if ($strTail.Length -gt 1500) { $strTail = $strTail.Substring($strTail.Length - 1500) }
            $listDetail.Add(('Output tail: {0}' -f $strTail))
        }
        $listStep.Add(('The client ended with exit code {0}.' -f $intExit))
        if ($intExit -ne 0) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('The client failed with exit code {0}.' -f $intExit); Steps = @($listStep); Detail = @($listDetail) }
        }
        [pscustomobject]@{ Succeeded = $true; Summary = ('The client ended with exit code 0 for {0}. Check the application on the device.' -f $ProductName); Steps = @($listStep); Detail = @($listDetail) }
    } catch {
        $listDetail.Add([string]$_.Exception.Message)
        [pscustomobject]@{ Succeeded = $false; Summary = 'The install failed. The action log has the reason.'; Steps = @($listStep); Detail = @($listDetail) }
    } finally {
        if ($strTemp -and (Test-Path -LiteralPath $strTemp)) { Remove-Item -LiteralPath $strTemp -Force -ErrorAction SilentlyContinue }
    }
}

#endregion Remote script blocks

#region Public functions

function Install-DeviceInspectorRuckZuckPackage {
    # .SYNOPSIS
    # Installs a RuckZuck catalog package on a device with the RuckZuck client of that device.
    #
    # .DESCRIPTION
    # The device runs RZGet.exe, which an administrator put in the RuckZuck folder of Program
    # Files. The function checks the Authenticode signature of that file first and refuses an
    # unsigned or changed file. The command line holds the product name, the vendor and the
    # version of the catalog entry. It holds no secret and no device data. The function never
    # downloads the client and never runs text from the service. The window asks for a
    # confirmation that names the product and the device.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ProductName
    # The product name of the catalog entry.
    #
    # .PARAMETER Manufacturer
    # The vendor of the catalog entry.
    #
    # .PARAMETER ProductVersion
    # The version of the catalog entry. Empty means the version that the client picks.
    #
    # .PARAMETER DryRun
    # Check the client and its signature and list the command only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Install-DeviceInspectorRuckZuckPackage -ComputerName 'WS01' -ProductName '7-Zip' -DryRun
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
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$ProductName,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$Manufacturer = '',
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$ProductVersion = '',
        [Parameter(Mandatory = $false)][switch]$DryRun,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Install RuckZuck package'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockRuckZuckInstall
            ArgumentList = @($ProductName, $Manufacturer, $ProductVersion)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

#endregion Public functions
