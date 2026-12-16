Set-StrictMode -Version Latest

# The busy check of the P20 changes. Its text goes to the device as an argument of each
# change script block, so that the check runs on the device, in the same call, right
# before the change. It reads only. An empty result means: no task sequence, no client
# setup and no installation runs. A probe that fails while the client answers gives a
# reason too, because an unknown state is not evidence that the device is free.

$script:scriptBlockP20Busy = {
    $ErrorActionPreference = 'Stop'
    if (@(Get-Process -Name 'ccmsetup', 'ccmrepair' -ErrorAction SilentlyContinue).Count -gt 0) {
        return 'client setup or client repair runs'
    }
    if (@(Get-Process -Name 'TSManager', 'TsmBootstrapper' -ErrorAction SilentlyContinue).Count -gt 0) {
        return 'a task sequence runs'
    }
    # Windows Installer holds this mutex while an installation changes the system.
    $objMutex = $null
    try {
        $objMutex = [System.Threading.Mutex]::OpenExisting('Global\_MSIExecute')
        $objMutex.Dispose()
        return 'a Windows Installer installation runs'
    } catch [System.Threading.WaitHandleCannotBeOpenedException] {
        $objMutex = $null
    } catch [System.UnauthorizedAccessException] {
        return 'a Windows Installer installation runs'
    } catch {
        return ('it is not known whether a Windows Installer installation runs ({0})' -f $_.Exception.GetType().Name)
    }
    try {
        $null = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
    } catch {
        # A client that does not answer installs nothing. The process checks above still apply.
        return ''
    }
    $arrProbe = @(
        @{ Namespace = 'root\ccm\SoftMgmtAgent'; Class = 'CCM_TSExecutionRequest'; Reason = 'a task sequence runs'; Test = { param($o) $null -ne $o.PSObject.Properties['State'] -and [string]$o.State -ne 'Completed' } }
        @{ Namespace = 'root\ccm\SoftMgmtAgent'; Class = 'CCM_ExecutionRequestEx'; Reason = 'a package or program runs'; Test = { param($o) $null -ne $o.PSObject.Properties['State'] -and [string]$o.State -eq 'Running' } }
        @{ Namespace = 'root\ccm\ClientSDK'; Class = 'CCM_Application'; Reason = 'an application installation runs'; Test = { param($o) $null -ne $o.PSObject.Properties['EvaluationState'] -and @(5, 6, 7, 10, 11, 12) -contains [int]$o.EvaluationState } }
        @{ Namespace = 'root\ccm\ClientSDK'; Class = 'CCM_SoftwareUpdate'; Reason = 'a software update installation runs'; Test = { param($o) $null -ne $o.PSObject.Properties['EvaluationState'] -and @(2, 3, 4, 5, 6, 7, 11) -contains [int]$o.EvaluationState } }
    )
    foreach ($hashtableProbe in $arrProbe) {
        try {
            $arrItem = @(Get-CimInstance -Namespace $hashtableProbe.Namespace -ClassName $hashtableProbe.Class)
        } catch {
            return ('it is not known whether an installation runs ({0} cannot be read)' -f $hashtableProbe.Class)
        }
        foreach ($objItem in $arrItem) {
            if ($null -ne $objItem -and (& $hashtableProbe.Test $objItem)) {
                return $hashtableProbe.Reason
            }
        }
    }
    return ''
}
