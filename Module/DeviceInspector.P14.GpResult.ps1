Set-StrictMode -Version Latest

# The Group Policy result of one device. The module dot-sources this file, so its functions
# belong to DeviceInspectorCommon and use its helpers. gpresult.exe writes a temporary HTML
# file on the device, so the script block is named scriptBlockChange* and takes the dry run
# as a mandatory first argument. The script block removes the file in every case. The report
# holds policy settings of the device: it goes to the caller only, never to a log.

# Empty: the device uses its own gpresult.exe and its own temporary folder. No function takes
# them from a caller. The tests set them.
$script:strGpResultCommandPath = ''
$script:strGpResultFolder = ''

#region Remote script blocks that change

# Runs on the device. With a user name the report holds the user and the computer part,
# without one only the computer part.
$script:scriptBlockChangeGpResult = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$UserName,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$CommandPath,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Folder
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strCommand = $CommandPath
    if ($strCommand -eq '') {
        # On ARM64 only the gpresult.exe in SysWOW64 writes an HTML report.
        $strSystemFolder = 'System32'
        if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') {
            $strSystemFolder = 'SysWOW64'
        }
        $strCommand = Join-Path -Path (Join-Path -Path $env:SystemRoot -ChildPath $strSystemFolder) -ChildPath 'gpresult.exe'
    }
    $strFolder = $Folder
    if ($strFolder -eq '') {
        $strFolder = [System.IO.Path]::GetTempPath()
    }
    $strPath = Join-Path -Path $strFolder -ChildPath ('DeviceInspector-gpresult-{0}.html' -f [guid]::NewGuid().ToString('N'))
    $arrArgument = @('/scope', 'computer')
    if ($UserName -ne '') {
        $arrArgument = @('/user', $UserName)
    }
    $strCommandText = 'gpresult.exe {0} /h {1} /f' -f ($arrArgument -join ' '), $strPath

    $strHtml = ''
    $strOutput = ''
    $objExitCode = $null
    $boolRemoved = $true
    if ($DryRun) {
        $listStep.Add(('Dry run: would run {0}, read the report and remove the file.' -f $strCommandText))
    } else {
        try {
            $listStep.Add(('Run {0}.' -f $strCommandText))
            # Windows PowerShell 5.1 turns redirected error output of a program into a
            # terminating error when the preference is Stop.
            $ErrorActionPreference = 'Continue'
            $strOutput = (@(& $strCommand @arrArgument '/h' $strPath '/f' 2>&1 | ForEach-Object { [string]$_ }) -join ' ').Trim()
            $objExitCode = $LASTEXITCODE
            $ErrorActionPreference = 'Stop'
            if (Test-Path -LiteralPath $strPath -PathType Leaf) {
                # ReadAllText takes the encoding from the byte order mark of the file.
                $strHtml = [System.IO.File]::ReadAllText($strPath)
            }
        } catch {
            $strOutput = ('{0} {1}' -f $strOutput, $_.Exception.Message).Trim()
        } finally {
            if (Test-Path -LiteralPath $strPath) {
                Remove-Item -LiteralPath $strPath -Force -ErrorAction SilentlyContinue
                $boolRemoved = -not (Test-Path -LiteralPath $strPath)
                if ($boolRemoved) {
                    $listStep.Add('Removed the temporary file.')
                }
            }
        }
    }
    [pscustomobject]@{
        Html     = $strHtml
        Output   = $strOutput
        ExitCode = $objExitCode
        Path     = $strPath
        Removed  = $boolRemoved
        Steps    = @($listStep)
    }
}

#endregion Remote script blocks that change

#region Public functions

function Get-DeviceInspectorGpResult {
    # .SYNOPSIS
    # Reads the Group Policy result of a device as an HTML report.
    #
    # .DESCRIPTION
    # Runs gpresult.exe on the device over WinRM. The program writes the report to a
    # temporary file on the device. The function reads it and the device removes it.
    # No policy is refreshed or changed. Without UserName the report holds the
    # computer part only, because the account of the connection usually has no user
    # data on the device. With DryRun nothing runs on the device except the check of
    # the paths, and no file is written.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER UserName
    # Optional. A user that has signed in on the device, as DOMAIN\name. The report
    # then holds the user and the computer part.
    #
    # .PARAMETER DryRun
    # List the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objReport = Get-DeviceInspectorGpResult -ComputerName 'WS01'
    #
    # # $objReport.Html holds the report when $objReport.Succeeded is $true.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt (UTC), Mode (RUN or DRY RUN),
    # UserName, Succeeded, Html, Steps, Problems, ProblemDetail. Problems holds fixed
    # texts. ProblemDetail holds the raw text of a failure.
    #
    # .NOTES
    # Non-throwing contract for device failures.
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

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [ValidatePattern('^(|([A-Za-z0-9_.-]{1,64}\\)?[A-Za-z0-9_.$][A-Za-z0-9_.$ -]{0,103})\z')]
        [string]$UserName = '',

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableInvoke = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeGpResult
            ArgumentList = @($DryRun.IsPresent, $UserName, $script:strGpResultCommandPath, $script:strGpResultFolder)
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableInvoke['Credential'] = $Credential
        }
        $boolSucceeded = $false
        $strHtml = ''
        $arrStep = @()
        $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        try {
            $objRaw = @(Invoke-ActionDeviceScript @hashtableInvoke) | Select-Object -Last 1
            if ($null -eq $objRaw) {
                $listProblem.Add('The device returned no result.')
            } else {
                $arrStep = @($objRaw.Steps | ForEach-Object { [string]$_ })
                $strHtml = [string]$objRaw.Html
                $boolSucceeded = $DryRun.IsPresent -or ($strHtml.Trim().Length -gt 0)
                if (-not $boolSucceeded) {
                    $listProblem.Add('The device made no Group Policy report. The log file has the reason.')
                    if ($UserName -ne '') {
                        $listProblem.Add('A user report exists only for a user who has signed in on the device.')
                    }
                    $listDetail.Add(('gpresult.exe exit code {0}: {1}' -f $objRaw.ExitCode, $objRaw.Output))
                }
                if (-not $objRaw.Removed) {
                    $listProblem.Add(('The temporary report file stays on the device: {0}' -f $objRaw.Path))
                }
            }
        } catch {
            $listProblem.Add(('Cannot read {0}. The log file has the reason.' -f $ComputerName))
            $listDetail.Add([string]$_.Exception.Message)
        }
        $strMode = 'RUN'
        if ($DryRun.IsPresent) {
            $strMode = 'DRY RUN'
        }
        [pscustomobject]@{
            ComputerName  = $ComputerName
            ReadAt        = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
            Mode          = $strMode
            UserName      = $UserName
            Succeeded     = $boolSucceeded
            Html          = $strHtml
            Steps         = [string[]]$arrStep
            Problems      = [string[]]@($listProblem)
            ProblemDetail = [string[]]@($listDetail)
        }
    }
}

#endregion Public functions
