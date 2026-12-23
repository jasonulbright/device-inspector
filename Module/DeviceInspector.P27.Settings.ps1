# Settings, pinned pages, page search, first run, site source and log retention. The
# settings live in the hashtable of the preferences file. The window reads and saves the
# file with Read-SuiteToolPrefs and Save-SuiteToolPrefs; these functions change only the
# hashtable. No password is a setting.

$script:hashtableSettingRule = [ordered]@{
    UserName                          = @{ Default = ''; Pattern = '^[^\x00-\x1F"/\[\]:;|=,+*?<>]{0,256}\z' }
    WinRmPort                         = @{ Default = 0; Low = 0; High = 65535 }
    WinRmUseSsl                       = @{ Default = $false; Flag = $true }
    Theme                             = @{ Default = ''; Pattern = '^(Dark|Light|System|HighContrast)?\z' }
    AllowUnsignedScripts              = @{ Default = $false; Flag = $true }
    ScriptSignerThumbprint            = @{ Default = ''; Pattern = '^([0-9A-F]{40})?\z' }
    TrustAnyScriptSigner              = @{ Default = $false; Flag = $true }
    ShowPingButton                    = @{ Default = $false; Flag = $true }
    HideTaskSequenceAdvertisements    = @{ Default = $false; Flag = $true }
    HideNonUserExperienceApplications = @{ Default = $false; Flag = $true }
    HideShutdownRestartGroup          = @{ Default = $false; Flag = $true }
    HideBusinessHours                 = @{ Default = $false; Flag = $true }
    CollectionVariableNameFilter      = @{ Default = ''; Pattern = '^[^\x00-\x1F]{0,256}\z' }
    ClientInstallSiteCode             = @{ Default = ''; Pattern = '^([A-Za-z0-9]{3})?\z' }
    ClientInstallManagementPoint      = @{ Default = ''; Pattern = '^[A-Za-z0-9_.-]{0,255}\z' }
    ClientInstallScript               = @{ Default = ''; Pattern = '^[\s\S]{0,65536}\z' }
    ReinstallUsePkiCert               = @{ Default = $false; Flag = $true }
    ReinstallNoCrlCheck               = @{ Default = $false; Flag = $true }
    ReinstallManagementPoint          = @{ Default = ''; Pattern = '^[A-Za-z0-9.-]{0,255}\z' }
    ReinstallSource                   = @{ Default = ''; Pattern = '^[^"\x00-\x1F]{0,260}\z' }
    ReinstallSiteCode                 = @{ Default = ''; Pattern = '^([A-Za-z0-9]{3})?\z' }
    ReinstallArgument                 = @{ Default = ''; Pattern = '^(?![\s\S]*(?i:regtoken|password|passwd|pwd=|secret|apikey))[^\x00-\x1F]{0,2000}\z' }
    SetupComplete                     = @{ Default = $false; Flag = $true }
    UpdateCheckEnabled                = @{ Default = $true; Flag = $true }
    UpdateCheckIntervalHours          = @{ Default = 24; Low = 1; High = 720 }
    UpdateLastCheckUtc                = @{ Default = ''; Pattern = '^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z)?\z' }
}

function Get-DeviceInspectorSettingDefault {
    # .SYNOPSIS
    # Returns the settings that the application adds to its preferences, with their defaults.
    #
    # .DESCRIPTION
    # Add the entries to the Defaults of Read-SuiteToolPrefs: that function drops a key of
    # the file that has no default.
    #
    # .EXAMPLE
    # $hashtableDefault = Get-DeviceInspectorSettingDefault
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    $hashtableDefault = @{}
    foreach ($objEntry in $script:hashtableSettingRule.GetEnumerator()) { $hashtableDefault[$objEntry.Key] = $objEntry.Value.Default }
    $hashtableDefault['RecentDevices'] = @()
    $hashtableDefault['PinnedPages'] = @('Device', 'Client Actions', 'Logs')
    # The collapsed groups of the navigation pane. $null is a missing list: Get-DeviceInspectorNavigationCollapsed gives the default.
    $hashtableDefault['NavCollapsedGroups'] = $null
    $hashtableDefault
}

function Set-DeviceInspectorSetting {
    # .SYNOPSIS
    # Checks one setting value and writes it into the preferences hashtable.
    #
    # .DESCRIPTION
    # Returns Succeeded and Message. A wrong value leaves the hashtable as it was. A
    # thumbprint is stored in upper case with no spaces.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .PARAMETER Name
    # The setting name.
    #
    # .PARAMETER Value
    # The new value.
    #
    # .EXAMPLE
    # Set-DeviceInspectorSetting -Settings $hashtablePrefs -Name WinRmPort -Value 5986
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][AllowNull()][AllowEmptyString()][object]$Value
    )

    if (-not $script:hashtableSettingRule.Contains($Name)) {
        return [pscustomobject]@{ Succeeded = $false; Message = ('{0} is not a setting.' -f $Name) }
    }
    $hashtableRule = $script:hashtableSettingRule[$Name]
    $objNew = $null
    if ($hashtableRule.ContainsKey('Flag')) {
        if ($Value -is [bool]) { $objNew = $Value }
    } elseif ($hashtableRule.ContainsKey('Low')) {
        $intValue = 0
        if ([int]::TryParse([string]$Value, [ref]$intValue) -and $intValue -ge $hashtableRule.Low -and $intValue -le $hashtableRule.High) { $objNew = $intValue }
    } else {
        $strValue = [string]$Value
        if ($Name -eq 'ScriptSignerThumbprint') {
            # A thumbprint from the certificate window has spaces and an invisible left-to-right mark.
            $strValue = ($strValue -replace '[\s\u200E\u200F]', '').ToUpperInvariant()
        } elseif ($Name -ne 'ClientInstallScript') {
            $strValue = $strValue.Trim()
        }
        if ($strValue -match $hashtableRule.Pattern) { $objNew = $strValue }
    }
    if ($null -eq $objNew) {
        return [pscustomobject]@{ Succeeded = $false; Message = ('The value of {0} is not valid. The old value stays.' -f $Name) }
    }
    $Settings[$Name] = $objNew
    [pscustomobject]@{ Succeeded = $true; Message = ('{0} is saved.' -f $Name) }
}

function Add-DeviceInspectorRecentDevice {
    # .SYNOPSIS
    # Puts a device at the start of the list of the last ten devices.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .PARAMETER ComputerName
    # The connected device.
    #
    # .EXAMPLE
    # Add-DeviceInspectorRecentDevice -Settings $hashtablePrefs -ComputerName 'WS01'
    [CmdletBinding()]
    [OutputType([string], [object[]])]
    param (
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName
    )

    $arrOld = @()
    if ($Settings.ContainsKey('RecentDevices')) { $arrOld = @($Settings['RecentDevices'] | Where-Object { $_ -and [string]$_ -ne $ComputerName }) }
    $arrNew = @(@($ComputerName) + $arrOld | Select-Object -First 10)
    $Settings['RecentDevices'] = $arrNew
    $arrNew
}

function Set-DeviceInspectorPinnedPage {
    # .SYNOPSIS
    # Pins a page to the home page or removes the pin.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .PARAMETER Name
    # The page name.
    #
    # .PARAMETER Unpin
    # Remove the pin.
    #
    # .EXAMPLE
    # Set-DeviceInspectorPinnedPage -Settings $hashtablePrefs -Name 'Services'
    [CmdletBinding()]
    [OutputType([string], [object[]])]
    param (
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$Name,
        [Parameter()][switch]$Unpin
    )

    $arrPinned = @()
    if ($Settings.ContainsKey('PinnedPages')) { $arrPinned = @($Settings['PinnedPages'] | Where-Object { $_ }) }
    if ($Unpin) {
        $arrPinned = @($arrPinned | Where-Object { $_ -ne $Name })
    } elseif ($arrPinned -notcontains $Name) {
        $arrPinned = @($arrPinned + $Name)
    }
    $Settings['PinnedPages'] = $arrPinned
    $arrPinned
}

function Select-DeviceInspectorPage {
    # .SYNOPSIS
    # Selects pages for the search box or for the tiles of the home page.
    #
    # .PARAMETER Page
    # The pages of the window: objects with Name, Title and Description.
    #
    # .PARAMETER Text
    # The search text. Each word must be in the title. A blank text returns no page.
    #
    # .PARAMETER Pinned
    # The pinned page names. Returns those pages in the order of the pins. A name with no page is left out.
    #
    # .EXAMPLE
    # Select-DeviceInspectorPage -Page $arrPage -Text 'serv'
    [CmdletBinding(DefaultParameterSetName = 'Text')]
    [OutputType([object])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Page,
        [Parameter(Mandatory = $true, ParameterSetName = 'Text')][AllowEmptyString()][string]$Text,
        [Parameter(Mandatory = $true, ParameterSetName = 'Pinned')][AllowEmptyCollection()][string[]]$Pinned
    )

    if ($PSCmdlet.ParameterSetName -eq 'Pinned') {
        foreach ($strName in $Pinned) { $Page | Where-Object { $_.Name -eq $strName } | Select-Object -First 1 }
        return
    }
    $arrWord = @($Text.Trim() -split '\s+' | Where-Object { $_ })
    if ($arrWord.Count -eq 0) { return }
    foreach ($objPage in $Page) {
        $strTitle = [string]$objPage.Title
        if (@($arrWord | Where-Object { $strTitle.IndexOf($_, [System.StringComparison]::OrdinalIgnoreCase) -lt 0 }).Count -eq 0) { $objPage }
    }
}

function Resolve-DeviceInspectorTheme {
    # .SYNOPSIS
    # Returns Dark, Light or HighContrast for the theme setting.
    #
    # .DESCRIPTION
    # System follows the app theme of Windows. A blank setting follows the earlier dark
    # switch, so an old preferences file keeps its theme.
    #
    # .PARAMETER Theme
    # The Theme setting.
    #
    # .PARAMETER DarkMode
    # The dark switch of the preferences.
    #
    # .PARAMETER PersonalizePath
    # The registry key with AppsUseLightTheme.
    #
    # .EXAMPLE
    # Resolve-DeviceInspectorTheme -Theme System
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter()][AllowEmptyString()][string]$Theme = '',
        [Parameter()][bool]$DarkMode = $true,
        [Parameter()][string]$PersonalizePath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    )

    switch ($Theme) {
        'Dark' { return 'Dark' }
        'Light' { return 'Light' }
        'HighContrast' { return 'HighContrast' }
        'System' {
            $objKey = Get-ItemProperty -LiteralPath $PersonalizePath -Name 'AppsUseLightTheme' -ErrorAction SilentlyContinue
            if ($null -ne $objKey -and [int]$objKey.AppsUseLightTheme -eq 0) { return 'Dark' }
            return 'Light'
        }
    }
    if ($DarkMode) { return 'Dark' }
    'Light'
}

function Get-DeviceInspectorScriptTrust {
    # .SYNOPSIS
    # Returns the script policy of the settings and a sentence that states the trust mode.
    #
    # .DESCRIPTION
    # A wrong stored thumbprint is not trusted and is named in Problem. A missing setting
    # counts as off, so the default needs a signed script.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorScriptTrust -Settings $hashtablePrefs).Message
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][hashtable]$Settings)

    $boolUnsigned = [bool]($Settings['AllowUnsignedScripts'] -is [bool] -and $Settings['AllowUnsignedScripts'])
    $boolAny = [bool]($Settings['TrustAnyScriptSigner'] -is [bool] -and $Settings['TrustAnyScriptSigner'])
    $strThumbprint = [string]$Settings['ScriptSignerThumbprint']
    $strProblem = ''
    if ($strThumbprint -and $strThumbprint -notmatch '^[0-9A-Fa-f]{40}\z') {
        $strProblem = 'The stored signer thumbprint is not 40 hexadecimal characters. It is not used.'
        $strThumbprint = ''
    }
    $arrThumbprint = @($strThumbprint | Where-Object { $_ })
    $strMessage = if ($boolAny) {
        'A script runs when its signature is valid and this computer trusts the signer.'
    } elseif ($arrThumbprint.Count -gt 0) {
        'A script runs when its signature is valid and the signer is the given certificate.'
    } else {
        'No signer is set. Your own signed scripts do not run.'
    }
    if ($boolUnsigned) { $strMessage += ' A script with no signature also runs.' }
    [pscustomobject]@{
        Policy  = New-DeviceInspectorScriptPolicy -AllowUnsigned:$boolUnsigned -TrustAnySigner:$boolAny -SignerThumbprint $arrThumbprint
        Message = $strMessage
        Problem = $strProblem
    }
}

function Get-DeviceInspectorSignerCertificate {
    # .SYNOPSIS
    # Lists the code signing certificates of this computer for the certificate picker.
    #
    # .PARAMETER StorePath
    # The certificate stores to read.
    #
    # .EXAMPLE
    # Get-DeviceInspectorSignerCertificate
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][string[]]$StorePath = @('Cert:\CurrentUser\TrustedPublisher', 'Cert:\LocalMachine\TrustedPublisher', 'Cert:\CurrentUser\My')
    )

    $hashtableSeen = @{}
    foreach ($strPath in $StorePath) {
        foreach ($objCertificate in @(Get-ChildItem -LiteralPath $strPath -ErrorAction SilentlyContinue)) {
            if ($objCertificate -isnot [System.Security.Cryptography.X509Certificates.X509Certificate2]) { continue }
            $boolSigning = @($objCertificate.Extensions | Where-Object { $_ -is [System.Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension] } |
                    ForEach-Object { $_.EnhancedKeyUsages } | Where-Object { $_.Value -eq '1.3.6.1.5.5.7.3.3' }).Count -gt 0
            if (-not $boolSigning -or $hashtableSeen.ContainsKey($objCertificate.Thumbprint)) { continue }
            $hashtableSeen[$objCertificate.Thumbprint] = $true
            [pscustomobject]@{ Subject = $objCertificate.Subject; Thumbprint = $objCertificate.Thumbprint; NotAfter = $objCertificate.NotAfter; Store = $strPath }
        }
    }
}

function Resolve-DeviceInspectorSiteSetting {
    # .SYNOPSIS
    # Returns the SMS Provider and the site code that apply, their source and if they can be changed.
    #
    # .DESCRIPTION
    # Order: the site of the suite launcher (the site code is the launcher's), the site of a
    # trusted action pack (read only), the saved values.
    #
    # .PARAMETER Settings
    # The preferences hashtable, with SMSProvider and SiteCode.
    #
    # .PARAMETER Site
    # The object of Resolve-SuiteToolSite.
    #
    # .PARAMETER PackSetting
    # The object of Get-DeviceInspectorPackSetting.
    #
    # .EXAMPLE
    # Resolve-DeviceInspectorSiteSetting -Settings $hashtablePrefs -PackSetting (Get-DeviceInspectorPackSetting)
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter()][AllowNull()][object]$Site,
        [Parameter()][AllowNull()][object]$PackSetting
    )

    $strServer = [string]$Settings['SMSProvider']
    $strCode = [string]$Settings['SiteCode']
    $strSource = 'Saved'
    $boolReadOnly = $false
    $strMessage = 'The site is saved for your user account.'
    if ($null -ne $Site -and $Site.Active) {
        $strSource = 'Launcher'
        $strCode = [string]$Site.SiteCode
        $strMessage = 'The suite launcher chose the site. Change the site code in the launcher.'
    } elseif ($null -ne $PackSetting -and $PackSetting.IsSiteReadOnly) {
        $strSource = 'Pack'
        if ($PackSetting.SiteServer) { $strServer = [string]$PackSetting.SiteServer }
        if ($PackSetting.SiteCode) { $strCode = [string]$PackSetting.SiteCode }
        $boolReadOnly = $true
        $strMessage = 'A trusted action pack sets the site. It cannot be changed here.'
    } elseif (-not $strServer -and -not $strCode) {
        $strSource = 'None'
        $strMessage = 'No site is set. The application reads the device only.'
    }
    [pscustomobject]@{ SiteServer = $strServer; SiteCode = $strCode; Source = $strSource; IsReadOnly = $boolReadOnly; Message = $strMessage }
}

function Set-DeviceInspectorSiteSetting {
    # .SYNOPSIS
    # Saves or clears the SMS Provider and the site code in the preferences hashtable.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER Clear
    # Clear the saved site.
    #
    # .EXAMPLE
    # Set-DeviceInspectorSiteSetting -Settings $hashtablePrefs -SiteServer 'sms01.example.com' -SiteCode 'XYZ'
    [CmdletBinding(DefaultParameterSetName = 'Save')]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter(ParameterSetName = 'Save')][AllowEmptyString()][string]$SiteServer = '',
        [Parameter(ParameterSetName = 'Save')][AllowEmptyString()][string]$SiteCode = '',
        [Parameter(Mandatory = $true, ParameterSetName = 'Clear')][switch]$Clear
    )

    if ($Clear) {
        $Settings['SMSProvider'] = ''
        $Settings['SiteCode'] = ''
        return [pscustomobject]@{ Succeeded = $true; Message = 'The saved site is cleared.' }
    }
    # The check needs a device name; this one is not used.
    $strNeutral = 'name'
    $objCheck = Test-DeviceInspectorInput -ComputerName $strNeutral -SiteServer $SiteServer -SiteCode $SiteCode
    if (-not $objCheck.IsValid -or -not $objCheck.SiteServer) {
        $strText = if ($objCheck.IsValid) { 'Enter an SMS Provider and a site code.' } else { $objCheck.Errors -join ' ' }
        return [pscustomobject]@{ Succeeded = $false; Message = $strText }
    }
    $Settings['SMSProvider'] = $objCheck.SiteServer
    $Settings['SiteCode'] = $objCheck.SiteCode.ToUpperInvariant()
    [pscustomobject]@{ Succeeded = $true; Message = 'The site is saved. No connection to the site was tested.' }
}

function Get-DeviceInspectorFirstRunState {
    # .SYNOPSIS
    # Tells if the setup steps must show, and what they start with.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .PARAMETER Site
    # The object of Resolve-SuiteToolSite.
    #
    # .PARAMETER PackSetting
    # The object of Get-DeviceInspectorPackSetting.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorFirstRunState -Settings $hashtablePrefs).Required
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter()][AllowNull()][object]$Site,
        [Parameter()][AllowNull()][object]$PackSetting
    )

    $objSite = Resolve-DeviceInspectorSiteSetting -Settings $Settings -Site $Site -PackSetting $PackSetting
    # A user of an earlier release has a saved site and no SetupComplete key.
    $boolDone = [bool]($Settings['SetupComplete'] -is [bool] -and $Settings['SetupComplete'])
    [pscustomobject]@{
        Required   = (-not $boolDone -and -not $Settings['SMSProvider'])
        Steps      = @('Welcome', 'Site', 'Review')
        SiteServer = $objSite.SiteServer
        SiteCode   = $objSite.SiteCode
        IsReadOnly = $objSite.IsReadOnly
    }
}

function Complete-DeviceInspectorFirstRun {
    # .SYNOPSIS
    # Ends the setup: Finish saves the optional site, Skip saves nothing but the end of the setup.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer. Blank with a blank site code means no site.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER Skip
    # The person skipped the setup.
    #
    # .EXAMPLE
    # Complete-DeviceInspectorFirstRun -Settings $hashtablePrefs -Skip
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter()][AllowEmptyString()][string]$SiteServer = '',
        [Parameter()][AllowEmptyString()][string]$SiteCode = '',
        [Parameter()][switch]$Skip
    )

    if (-not $Skip -and ($SiteServer.Trim() -or $SiteCode.Trim())) {
        $objSaved = Set-DeviceInspectorSiteSetting -Settings $Settings -SiteServer $SiteServer -SiteCode $SiteCode
        if (-not $objSaved.Succeeded) { return $objSaved }
    }
    $Settings['SetupComplete'] = $true
    [pscustomobject]@{ Succeeded = $true; Message = 'The setup is complete.' }
}

function Remove-DeviceInspectorOldLog {
    # .SYNOPSIS
    # Removes the application logs, startup transcripts and crash files older than the retention.
    #
    # .DESCRIPTION
    # Only files with the name form DeviceInspector-[kind-]yyyyMMdd-HHmmss are removed.
    # The action log has no date in its name and stays.
    #
    # .PARAMETER Path
    # The log folder.
    #
    # .PARAMETER Days
    # The retention in days.
    #
    # .PARAMETER DryRun
    # Return the names and remove nothing.
    #
    # .EXAMPLE
    # Remove-DeviceInspectorOldLog -Path .\Logs
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter()][ValidateRange(1, 3650)][int]$Days = 14,
        [Parameter()][switch]$DryRun
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return }
    $datetimeLimit = (Get-Date).AddDays(-$Days)
    foreach ($objFile in @(Get-ChildItem -LiteralPath $Path -File)) {
        if ($objFile.Name -notmatch '^DeviceInspector-(startup-|crash-)?\d{8}-\d{6}\.(log|txt)\z' -or $objFile.LastWriteTime -ge $datetimeLimit) { continue }
        if (-not $DryRun) {
            try {
                Remove-Item -LiteralPath $objFile.FullName -Force -ErrorAction Stop
            } catch {
                # A second window can hold the file open. The next start tries again.
                Write-Debug -Message $_.Exception.Message
                continue
            }
        }
        $objFile.Name
    }
}

function Get-DeviceInspectorSettingFileProblem {
    # .SYNOPSIS
    # Returns a message when the preferences file exists and cannot be read. The defaults apply then.
    #
    # .PARAMETER Path
    # The preferences file.
    #
    # .EXAMPLE
    # Get-DeviceInspectorSettingFileProblem -Path .\DeviceInspector.prefs.json
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    try {
        $null = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    } catch {
        Write-Debug -Message $_.Exception.Message
        'The settings file cannot be read. The default settings apply until you save a setting.'
    }
}
