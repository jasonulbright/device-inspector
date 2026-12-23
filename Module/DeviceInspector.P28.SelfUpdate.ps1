Set-StrictMode -Version Latest

# Update check and update of Device Inspector. Dot-source this file in the module.
# It uses the update functions of SuiteCommon. An update is installed only from a
# suite install, with the signed suite installer. The zip of a single tool is not
# signed, so a copy from a zip gets a notice only.

#region Public functions

function Get-DeviceInspectorUpdateState {
    # .SYNOPSIS
    # Tells whether a newer version exists.
    #
    # .DESCRIPTION
    # A suite install asks for the latest suite release and compares it with the
    # suite version. Any other copy asks for the latest Device Inspector release.
    # The lookup calls api.github.com and sends nothing about devices.
    #
    # .PARAMETER Path
    # The folder of Device Inspector.
    #
    # .PARAMETER Automatic
    # The check at start. It runs only when Enabled is true, and only when
    # IntervalHours passed since the last lookup.
    #
    # .PARAMETER Enabled
    # The setting of the automatic check.
    #
    # .PARAMETER IntervalHours
    # The hours between two automatic lookups.
    #
    # .PARAMETER LastCheckUtc
    # For a copy that is not in the suite: the time of the last lookup that the
    # caller stored. A suite install keeps this time itself.
    #
    # .EXAMPLE
    # Get-DeviceInspectorUpdateState -Path $PSScriptRoot
    #
    # .OUTPUTS
    # [pscustomobject] Source (Suite or Release), Current, Latest, Available,
    # CanInstall, ReleaseUrl, Checked, Summary, Error.
    #
    # .NOTES
    # A failed lookup does not throw. Error holds the reason.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $false)][switch]$Automatic,
        [Parameter(Mandatory = $false)][bool]$Enabled = $true,
        [Parameter(Mandatory = $false)][ValidateRange(1, 720)][int]$IntervalHours = 24,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$LastCheckUtc = ''
    )

    process {
        $objInstall = Get-SuiteInstallInfo -Path $Path
        $objState = [pscustomobject]@{
            Source = 'Release'; Current = ''; Latest = ''; Available = $false; CanInstall = $false
            ReleaseUrl = ''; Checked = $false; Summary = ''; Error = ''
        }
        if ($objInstall.Installed) {
            $objState.Source = 'Suite'
            $objState.Current = $objInstall.Version
        } else {
            $objState.Current = [string](Import-PowerShellDataFile -LiteralPath (Join-Path -Path $Path -ChildPath 'Module\DeviceInspectorCommon.psd1')).ModuleVersion
        }
        if ($Automatic -and -not $Enabled) {
            $objState.Summary = 'The automatic update check is off.'
            return $objState
        }
        if ($objInstall.Installed) {
            $objSuite = Get-SuiteUpdateState -InstalledVersion $objState.Current -Force:(-not $Automatic) -IntervalHours $IntervalHours
            $objState.Latest = $objSuite.Latest
            $objState.Available = $objSuite.Available
            $objState.CanInstall = $objSuite.Available
            $objState.ReleaseUrl = $objSuite.ReleaseUrl
            $objState.Checked = $objSuite.Checked
            $objState.Error = $objSuite.Error
        } else {
            if ($Automatic -and -not (Test-SuiteUpdateDue -LastCheckUtc $LastCheckUtc -IntervalHours $IntervalHours)) {
                $objState.Summary = 'The next automatic update check is not due.'
                return $objState
            }
            try {
                $objRelease = Get-SuiteLatestRelease -Repo 'jasonulbright/device-inspector'
                $objState.Checked = $true
                $objState.Latest = $objRelease.Version
                $objState.ReleaseUrl = $objRelease.Url
                $objState.Available = [bool]$objRelease.Version -and ((Compare-SuiteVersion -A $objState.Current -B $objRelease.Version) -lt 0)
            } catch {
                $objState.Error = $_.Exception.Message
            }
        }
        if ($objState.Available -and $objState.CanInstall) {
            $objState.Summary = 'Version {0} of the suite is available.' -f $objState.Latest
        } elseif ($objState.Available) {
            $objState.Summary = 'Version {0} is available. Get it from the release page.' -f $objState.Latest
        } elseif ($objState.Latest) {
            $objState.Summary = 'No newer version exists.'
        } else {
            $objState.Summary = 'The update check gave no answer.'
        }
        $objState
    }
}

function Install-DeviceInspectorUpdate {
    # .SYNOPSIS
    # Installs a newer suite release with its signed installer.
    #
    # .DESCRIPTION
    # Call it only when the user asks for the update. It downloads the suite
    # installer of the release, checks its SHA-256 against checksums.txt and the
    # Authenticode signature of the publisher, and starts it after this process
    # ends. The installer replaces every suite tool. It installs for the current
    # user. The caller closes the window when MustClose is true.
    #
    # .PARAMETER Path
    # The folder of Device Inspector.
    #
    # .PARAMETER Relaunch
    # The script to start after the install. Optional.
    #
    # .PARAMETER DryRun
    # Look up the version only. Nothing is downloaded.
    #
    # .EXAMPLE
    # Install-DeviceInspectorUpdate -Path $PSScriptRoot -DryRun
    #
    # .OUTPUTS
    # [pscustomobject] Succeeded, DryRun, Version, MustClose, Summary, Detail.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$Relaunch = '',
        [Parameter(Mandatory = $false)][switch]$DryRun
    )

    process {
        $objState = Get-DeviceInspectorUpdateState -Path $Path
        $scriptBlockResult = {
            param([bool]$boolSucceeded, [string]$strSummary, [bool]$boolClose = $false, [string[]]$arrDetail = @())
            [pscustomobject]@{ Succeeded = $boolSucceeded; DryRun = $DryRun.IsPresent; Version = [string]$objState.Latest; MustClose = $boolClose; Summary = $strSummary; Detail = @($arrDetail) }
        }
        if ($objState.Source -ne 'Suite') {
            return & $scriptBlockResult $false 'This copy is not part of a suite install, so it cannot update itself. Get the new version from the release page.'
        }
        if (-not $objState.CanInstall) {
            return & $scriptBlockResult $false $objState.Summary
        }
        if ($DryRun) {
            return & $scriptBlockResult $true ('Dry run: would download and verify SuiteSetup-{0}.exe, then install it.' -f $objState.Latest)
        }
        try {
            $strInstaller = Get-SuiteUpdateDownload -Version $objState.Latest
            $null = Start-SuiteUpdateInstaller -InstallerPath $strInstaller -Relaunch $Relaunch
        } catch {
            return & $scriptBlockResult $false 'The update was not started.' $false @($_.Exception.Message)
        }
        & $scriptBlockResult $true ('The installer of version {0} passed the checks. It runs after this window closes.' -f $objState.Latest) $true
    }
}

function Invoke-DeviceInspectorAutomaticUpdateCheck {
    # .SYNOPSIS
    # Runs the automatic update check at start for a copy that is not in a suite install.
    #
    # .DESCRIPTION
    # A suite install checks through the suite, so this function does nothing for it. Any
    # other copy asks for the latest release only when the setting is on and the interval
    # passed. The lookup calls api.github.com and sends nothing about devices. The caller
    # stores LastCheckUtc in the setting UpdateLastCheckUtc.
    #
    # .PARAMETER Path
    # The folder of Device Inspector.
    #
    # .PARAMETER Enabled
    # The setting UpdateCheckEnabled.
    #
    # .PARAMETER IntervalHours
    # The setting UpdateCheckIntervalHours.
    #
    # .PARAMETER LastCheckUtc
    # The setting UpdateLastCheckUtc. An empty text means no lookup yet.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorAutomaticUpdateCheck -Path $PSScriptRoot -Enabled $true -IntervalHours 24 -LastCheckUtc ''
    #
    # .OUTPUTS
    # [pscustomobject] Ran, State, LastCheckUtc, Summary. LastCheckUtc is empty when the
    # lookup did not run or did not get an answer, so the next start tries again.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261222.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $false)][bool]$Enabled = $true,
        [Parameter(Mandatory = $false)][ValidateRange(1, 720)][int]$IntervalHours = 24,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$LastCheckUtc = ''
    )

    process {
        $objResult = [pscustomobject]@{ Ran = $false; State = $null; LastCheckUtc = ''; Summary = '' }
        if ((Get-SuiteInstallInfo -Path $Path).Installed) {
            $objResult.Summary = 'A suite install checks for updates through the suite.'
            return $objResult
        }
        $objState = Get-DeviceInspectorUpdateState -Path $Path -Automatic -Enabled $Enabled -IntervalHours $IntervalHours -LastCheckUtc $LastCheckUtc
        $objResult.State = $objState
        $objResult.Summary = [string]$objState.Summary
        if ($objState.Checked) {
            $objResult.Ran = $true
            if (-not $objState.Error) { $objResult.LastCheckUtc = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture) }
        }
        $objResult
    }
}

#endregion Public functions
