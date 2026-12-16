Set-StrictMode -Version Latest

# Download of application content into the client cache. Dot-source this file in the
# module after DeviceInspectorActions.ps1: it uses Invoke-ActionOnDevice. Nothing is
# installed.

#region Remote script blocks

# Runs on the device. Calls DownloadContents of CCM_Application for one device-targeted
# application, then reads the cache of the client until a new item is complete.
$script:scriptBlockApplicationContentDownload = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$ApplicationId,
        [Parameter(Mandatory = $true)][int]$WaitSecond
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockCache = {
        @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CacheInfoEx')
    }
    try {
        $objApplication = Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_Application' |
            Where-Object { $_.IsMachineTarget -and [string]$_.Id -eq $ApplicationId } | Select-Object -First 1
        if ($null -eq $objApplication) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'The client has no device-targeted deployment with this ID. Nothing changed.'; Steps = @($listStep) }
        }
        $strName = [string]$objApplication.Name
        $listStep.Add(('{0}, revision {1}: install state {2}.' -f $strName, $objApplication.Revision, $objApplication.InstallState))
        $arrBefore = @(& $scriptBlockCache | ForEach-Object { [string]$_.CacheId })
        if ($DryRun) {
            $listStep.Add(('Dry run: would call CCM_Application.DownloadContents for {0}.' -f $strName))
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the client has the deployment. Nothing changed.'; Steps = @($listStep) }
        }
        $objReturn = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_Application' -MethodName 'DownloadContents' -Arguments @{
            Id = $ApplicationId; Revision = [string]$objApplication.Revision; IsMachineTarget = $true; Priority = 'High'
        }
        if ($null -ne $objReturn.ReturnValue -and [long]$objReturn.ReturnValue -ne 0) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('DownloadContents returned {0}.' -f $objReturn.ReturnValue); Steps = @($listStep) }
        }
        $listStep.Add('The client accepted DownloadContents.')
        $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
        do {
            $arrNew = @(& $scriptBlockCache | Where-Object { $arrBefore -notcontains [string]$_.CacheId -and [int]$_.ContentComplete -eq 1 })
            if ($arrNew.Count -gt 0) {
                foreach ($objItem in $arrNew) {
                    $listStep.Add(('New complete cache item: content {0}, cache ID {1}.' -f $objItem.ContentId, $objItem.CacheId))
                }
                return [pscustomobject]@{ Succeeded = $true; Summary = ('Content of {0} is in the client cache.' -f $strName); Steps = @($listStep) }
            }
            if ($WaitSecond -gt 0) { Start-Sleep -Seconds 3 }
        } while ($objWatch.Elapsed.TotalSeconds -lt $WaitSecond)
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The content download failed. The action log has the reason.'; Steps = @($listStep); Detail = @('DownloadContents: {0}' -f $_.Exception.Message) }
    }
    [pscustomobject]@{ Succeeded = $true; Summary = 'The client accepted the download. No new complete cache item showed in the wait time: the content was in the cache before, or the download continues.'; Steps = @($listStep) }
}

#endregion Remote script blocks

#region Public functions

function Save-DeviceInspectorApplicationContent {
    # .SYNOPSIS
    # Downloads the content of a deployed application to the client cache.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ApplicationId
    # The Id of the CCM_Application instance, ScopeId_.../Application_...
    #
    # .PARAMETER WaitSecond
    # The longest wait for the cache item.
    #
    # .PARAMETER DryRun
    # Check the deployment and list the call only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Save-DeviceInspectorApplicationContent -ComputerName 'WS01' -ApplicationId 'ScopeId_X/Application_Y' -DryRun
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
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_./-]{1,200}\z')][string]$ApplicationId,
        [Parameter(Mandatory = $false)][ValidateRange(0, 3600)][int]$WaitSecond = 300,
        [Parameter(Mandatory = $false)][switch]$DryRun,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Download application content'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockApplicationContentDownload
            ArgumentList = @($ApplicationId, $WaitSecond)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

#endregion Public functions
