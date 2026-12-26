Set-StrictMode -Version Latest

# Runs one chosen script on one or several devices. A script runs only through
# Invoke-DeviceInspectorScript. A dry run lists the targets and connects to no device.
# The action log holds the name, the hash and the status of each device. It holds no
# script text, no parameter value, no output and no error text.

$script:intP22OutputLimit = 1MB

function Protect-DeviceInspectorScriptText {
    # .SYNOPSIS
    # Replaces values that look like secrets in output and error text.
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)

    $strText = [regex]::Replace($Text, '(?s)-----BEGIN [A-Z ]*PRIVATE KEY-----.*?(-----END [A-Z ]*PRIVATE KEY-----|\z)', '***')
    $strText = [regex]::Replace($strText, '(?i)\b((?:password|passwd|pwd|secret|client_secret|api[_-]?key|access[_-]?key|token|sharedaccesskey|accountkey)["'']?\s*[:=]\s*)("[^"\r\n]*"|''[^''\r\n]*''|[^\s;,&]+)', '${1}***')
    $strText = [regex]::Replace($strText, '(?i)\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{12,}', '${1} ***')
    [regex]::Replace($strText, '(?i)(\b[a-z][a-z0-9+.-]*://[^/\s:@]+:)[^/\s@]+@', '${1}***@')
}

function Get-DeviceInspectorScriptConfirmText {
    # .SYNOPSIS
    # Returns the confirmation text of a run. It names the script and the number of devices.
    #
    # .EXAMPLE
    # Get-DeviceInspectorScriptConfirmText -Script $objScript -ComputerName 'WS01'
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][pscustomobject]$Script,
        [Parameter(Mandatory = $true)][string[]]$ComputerName
    )

    $strTarget = $ComputerName[0]
    if (@($ComputerName).Count -gt 1) { $strTarget = '{0} devices' -f @($ComputerName).Count }
    $strText = 'Run the script "{0}" on {1}?' -f $Script.Name, $strTarget
    if ($Script.Disruptive) { $strText += ' This script can restart the device, sign out users or delete data.' }
    elseif ($Script.Changes) { $strText += ' The script can change the device.' }
    $strText
}

# Runs on the target. Warnings and host messages join the output, so that they reach the result row.
$script:scriptBlockP22Remote = {
    param ($ScriptText, $ScriptParameter)
    $hashtableSplat = @{}
    foreach ($strKey in @($ScriptParameter.Keys)) { $hashtableSplat[$strKey] = $ScriptParameter[$strKey] }
    & ([scriptblock]::Create($ScriptText)) @hashtableSplat 3>&1 6>&1
}

function Start-DeviceInspectorScriptJob {
    # .SYNOPSIS
    # Starts the script on one device as a job. It exists so that tests can replace it.
    [CmdletBinding()]
    [OutputType([System.Management.Automation.Job])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter()][hashtable]$Parameter = @{},
        [Parameter()][System.Management.Automation.PSCredential]$Credential
    )

    $hashtableInvoke = @{
        ComputerName = $ComputerName
        AsJob        = $true
        ArgumentList = @($Text, $Parameter)
        ScriptBlock  = $script:scriptBlockP22Remote
    }
    if ($null -ne $Credential) { $hashtableInvoke['Credential'] = $Credential }
    Invoke-InspectorRemoteCommand -Argument $hashtableInvoke
}

function Receive-DeviceInspectorScriptJob {
    # .SYNOPSIS
    # Returns the output and the errors that a job has so far.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][System.Management.Automation.Job]$Job)

    $arrError = @()
    $arrOutput = @(Receive-Job -Job $Job -ErrorAction SilentlyContinue -ErrorVariable arrError -WarningAction SilentlyContinue)
    $arrMessage = @($arrError | ForEach-Object { [string]$_.Exception.Message })
    foreach ($objChild in $Job.ChildJobs) {
        if ($null -ne $objChild.JobStateInfo.Reason) { $arrMessage += [string]$objChild.JobStateInfo.Reason.Message }
    }
    # A refused logon shows when the job ends. The target is recorded, so no other attempt is made.
    $exceptionRefused = Test-InspectorCredentialJob -Job $Job -Credential $null
    if ($null -ne $exceptionRefused) { $arrMessage = @([string]$exceptionRefused.Message) }
    $strOutput = ''
    if ($arrOutput.Count -gt 0) {
        $strOutput = (($arrOutput | Out-String -Width 200)).TrimEnd()
        if ($strOutput.Length -gt $script:intP22OutputLimit) {
            $strOutput = $strOutput.Substring(0, $script:intP22OutputLimit) + "`r`n[output cut]"
        }
    }
    [pscustomobject]@{
        Output = Protect-DeviceInspectorScriptText -Text $strOutput
        Errors = Protect-DeviceInspectorScriptText -Text ((@($arrMessage | Select-Object -Unique)) -join "`r`n")
    }
}

function New-DeviceInspectorScriptResult {
    # .SYNOPSIS
    # Builds one row of the result grid.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][ValidateSet('Planned', 'Succeeded', 'CompletedWithErrors', 'Failed', 'TimedOut', 'Cancelled', 'Blocked')][string]$Status,
        [Parameter()][string]$Detail = '',
        [Parameter()][double]$Duration = 0,
        [Parameter()][string]$Output = '',
        [Parameter()][string]$ErrorText = ''
    )

    [pscustomobject]@{
        ComputerName = $ComputerName
        Status       = $Status
        Detail       = $Detail
        Duration     = [math]::Round($Duration, 1)
        Output       = $Output
        Errors       = $ErrorText
    }
}

function Invoke-DeviceInspectorScript {
    # .SYNOPSIS
    # Runs a chosen script on one or several devices.
    #
    # .DESCRIPTION
    # Script is an entry of Get-DeviceInspectorScriptLibrary or New-DeviceInspectorEditorScript.
    # The file is verified again before the run. A dry run returns one Planned row for each
    # target and connects to no device. A script with the Disruptive mark needs
    # ConfirmDisruptive. More than one target needs a shipped or a signed script.
    #
    # .PARAMETER Parameter
    # The parameter values that every device receives. A script with a mandatory parameter that this hashtable does not
    # hold is blocked before it connects to a device.
    #
    # .PARAMETER TimeoutSeconds
    # The time limit for each device. A device over the limit keeps its partial output.
    #
    # .PARAMETER ShouldCancel
    # A script block. The run stops when it returns $true.
    #
    # .PARAMETER OnResult
    # A script block that receives each result row when the row is ready.
    #
    # .PARAMETER LogPath
    # The action log file. A run writes a STARTED line and a result line. A dry run writes its
    # result line.
    #
    # .EXAMPLE
    # $objScript = Get-DeviceInspectorScriptLibrary -Tier Shipped | Where-Object Name -eq 'Get free disk space'
    # Invoke-DeviceInspectorScript -Script $objScript -ComputerName WS01, WS02 -Policy (New-DeviceInspectorScriptPolicy) -DryRun
    #
    # # Lists the two targets. Nothing runs.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][pscustomobject]$Script,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string[]]$ComputerName,
        [Parameter(Mandatory = $true)][pscustomobject]$Policy,
        [Parameter()][hashtable]$Parameter = @{},
        [Parameter()][switch]$DryRun,
        [Parameter()][switch]$ConfirmDisruptive,
        [Parameter()][ValidateRange(1, 64)][int]$ThrottleLimit = 5,
        [Parameter()][ValidateRange(1, 86400)][int]$TimeoutSeconds = 600,
        [Parameter()][ValidateRange(1, 1000)][int]$BatchLimit = 50,
        [Parameter()][System.Management.Automation.PSCredential]$Credential,
        [Parameter()][scriptblock]$ShouldCancel,
        [Parameter()][scriptblock]$OnResult,
        [Parameter()][string]$LogPath
    )

    # A device name is not case-sensitive. Each device runs the script once.
    $setTarget = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
    $arrTarget = @($ComputerName | Where-Object { $setTarget.Add($_) })
    $boolMulti = $arrTarget.Count -gt 1
    $objCheck = Test-DeviceInspectorScriptRun -Script $Script -Policy $Policy -MultiDevice:$boolMulti
    $strReason = $objCheck.Reason
    if ($objCheck.Allowed -and $arrTarget.Count -gt $BatchLimit) {
        $strReason = 'The list has {0} devices. The batch limit is {1}.' -f $arrTarget.Count, $BatchLimit
    } elseif ($objCheck.Allowed -and $Script.Disruptive -and -not $ConfirmDisruptive -and -not $DryRun) {
        $strReason = 'This script can restart the device, sign out users or delete data. Confirm that first.'
    }
    if (-not $strReason -and $objCheck.Allowed) {
        # A mandatory parameter with no value would stop the script at a prompt on the device that nobody can answer.
        $arrNeeded = @(Get-DeviceInspectorScriptMandatoryParameter -Text ([string]$objCheck.Text) | Where-Object { -not $Parameter.ContainsKey($_) })
        if ($arrNeeded.Count -gt 0) {
            $strReason = 'The script "{0}" needs a value for {1}. No value was passed. Nothing ran.' -f $Script.Name, ($arrNeeded -join ', ')
        }
    }

    $listResult = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $strActionId = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $scriptBlockAdd = {
        param($objRow)
        $listResult.Add($objRow)
        if ($null -ne $OnResult) { $null = & $OnResult $objRow }
    }
    $scriptBlockLog = {
        param($strOutcome, $strSummary, $arrStep)
        if (-not $LogPath) { return }
        $objRecord = New-DeviceInspectorActionRecord -Action ('Run script {0}' -f $Script.Name) -ComputerName ($arrTarget -join ',') -DryRun $DryRun.IsPresent -Succeeded ($strOutcome -eq 'OK') -Outcome $strOutcome -ActionId $strActionId -Summary $strSummary -Steps ([string[]]$arrStep) -Account (Get-DeviceInspectorActionAccount -Credential $Credential)
        $null = Write-DeviceInspectorActionLog -Path $LogPath -Result $objRecord
    }
    $scriptBlockReturn = {
        $intBad = @($listResult | Where-Object { $_.Status -notin 'Succeeded', 'Planned' }).Count
        $strOutcome = 'OK'
        if ($intBad -gt 0) { $strOutcome = 'FAILED' }
        $strSummary = if ($DryRun) { 'Dry run: {0} target(s). Nothing ran.' -f $listResult.Count } else { '{0} of {1} device(s) succeeded.' -f ($listResult.Count - $intBad), $listResult.Count }
        if ($strReason) { $strSummary = $strReason }
        & $scriptBlockLog $strOutcome $strSummary @($listResult | ForEach-Object { '{0}: {1}' -f $_.ComputerName, $_.Status })
        [pscustomobject]@{
            ActionId = $strActionId
            Script   = $Script.Name
            Tier     = $Script.Tier
            Sha256   = $Script.Sha256
            DryRun   = $DryRun.IsPresent
            Allowed  = (-not $strReason)
            Summary  = $strSummary
            Results  = $listResult.ToArray()
        }
    }

    if ($strReason) {
        foreach ($strTarget in $arrTarget) { & $scriptBlockAdd (New-DeviceInspectorScriptResult -ComputerName $strTarget -Status 'Blocked' -Detail $strReason) }
        return (& $scriptBlockReturn)
    }
    if ($DryRun) {
        foreach ($strTarget in $arrTarget) {
            & $scriptBlockAdd (New-DeviceInspectorScriptResult -ComputerName $strTarget -Status 'Planned' -Detail ('Would run "{0}" (SHA-256 {1}).' -f $Script.Name, $Script.Sha256))
        }
        return (& $scriptBlockReturn)
    }

    & $scriptBlockLog 'STARTED' ('Script SHA-256 {0}, {1} device(s).' -f $Script.Sha256, $arrTarget.Count) @()
    $objQueue = New-Object -TypeName 'System.Collections.Generic.Queue[string]'
    foreach ($strTarget in $arrTarget) { $objQueue.Enqueue($strTarget) }
    $hashtableRunning = @{}
    $boolCancel = $false
    try {
        while ($objQueue.Count -gt 0 -or $hashtableRunning.Count -gt 0) {
            if (-not $boolCancel -and $null -ne $ShouldCancel) { $boolCancel = [bool](& $ShouldCancel) }
            if ($boolCancel) {
                while ($objQueue.Count -gt 0) {
                    & $scriptBlockAdd (New-DeviceInspectorScriptResult -ComputerName $objQueue.Dequeue() -Status 'Cancelled' -Detail 'Cancelled before the start.')
                }
            }
            while ($objQueue.Count -gt 0 -and $hashtableRunning.Count -lt $ThrottleLimit) {
                $strTarget = $objQueue.Dequeue()
                try {
                    $hashtableStart = @{ ComputerName = $strTarget; Text = $objCheck.Text; Parameter = $Parameter }
                    if ($null -ne $Credential) { $hashtableStart['Credential'] = $Credential }
                    $objJob = Start-DeviceInspectorScriptJob @hashtableStart
                    $hashtableRunning[$strTarget] = @{ Job = $objJob; Watch = [System.Diagnostics.Stopwatch]::StartNew() }
                } catch {
                    & $scriptBlockAdd (New-DeviceInspectorScriptResult -ComputerName $strTarget -Status 'Failed' -Detail 'The run did not start.' -ErrorText (Protect-DeviceInspectorScriptText -Text $_.Exception.Message))
                }
            }
            foreach ($strTarget in @($hashtableRunning.Keys)) {
                $hashtableItem = $hashtableRunning[$strTarget]
                $objJob = $hashtableItem.Job
                $strState = [string]$objJob.State
                $strStatus = $null
                $strDetail = ''
                if ($strState -in 'Completed', 'Failed', 'Stopped', 'Disconnected', 'Blocked') {
                    $strStatus = 'Failed'
                    if ($strState -eq 'Completed') { $strStatus = 'Succeeded' }
                } elseif ($boolCancel) {
                    $strStatus = 'Cancelled'
                    $strDetail = 'Cancelled during the run. Inspect the device to see its state.'
                } elseif ($hashtableItem.Watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
                    $strStatus = 'TimedOut'
                    $strDetail = 'No result in {0} seconds. The output is partial. Inspect the device to see its state.' -f $TimeoutSeconds
                }
                if ($null -eq $strStatus) { continue }
                $objData = Receive-DeviceInspectorScriptJob -Job $objJob
                if ($strStatus -eq 'Succeeded' -and $objData.Errors) { $strStatus = 'CompletedWithErrors' }
                if ($strStatus -in 'Cancelled', 'TimedOut') { Stop-Job -Job $objJob }
                Remove-Job -Job $objJob -Force
                $hashtableRunning.Remove($strTarget)
                & $scriptBlockAdd (New-DeviceInspectorScriptResult -ComputerName $strTarget -Status $strStatus -Detail $strDetail -Duration $hashtableItem.Watch.Elapsed.TotalSeconds -Output $objData.Output -ErrorText $objData.Errors)
            }
            if ($hashtableRunning.Count -gt 0) { Start-Sleep -Milliseconds 200 }
        }
    } finally {
        foreach ($hashtableItem in @($hashtableRunning.Values)) {
            Stop-Job -Job $hashtableItem.Job
            Remove-Job -Job $hashtableItem.Job -Force
        }
    }
    & $scriptBlockReturn
}
