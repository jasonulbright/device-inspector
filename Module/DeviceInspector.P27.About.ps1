# The facts of the About page, the prerequisites and the project pages.

$script:hashtableProjectPage = @{
    Readme     = 'https://github.com/jasonulbright/device-inspector#readme'
    Repository = 'https://github.com/jasonulbright/device-inspector'
    Releases   = 'https://github.com/jasonulbright/device-inspector/releases'
    MahApps    = 'https://mahapps.com/docs/'
}

function Start-DeviceInspectorBrowser {
    # .SYNOPSIS
    # Opens a web address with the default program. The only place that does, so tests can replace it.
    #
    # .PARAMETER Url
    # The address.
    #
    # .EXAMPLE
    # Start-DeviceInspectorBrowser -Url 'https://example.com'
    [CmdletBinding()]
    param ([Parameter(Mandatory = $true)][string]$Url)

    Start-Process -FilePath $Url
}

function Open-DeviceInspectorProjectPage {
    # .SYNOPSIS
    # Opens a page of the project in the browser.
    #
    # .PARAMETER Page
    # Readme, Repository, Releases or MahApps.
    #
    # .PARAMETER DryRun
    # Return the address and open nothing.
    #
    # .EXAMPLE
    # Open-DeviceInspectorProjectPage -Page Readme
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][ValidateSet('Readme', 'Repository', 'Releases', 'MahApps')][string]$Page,
        [Parameter()][switch]$DryRun
    )

    $strUrl = $script:hashtableProjectPage[$Page]
    if (-not $DryRun) { Start-DeviceInspectorBrowser -Url $strUrl }
    $strUrl
}

function Get-DeviceInspectorAbout {
    # .SYNOPSIS
    # Returns the version, the license, the notices and the runtime of the application.
    #
    # .PARAMETER ApplicationPath
    # The application folder.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorAbout).Version
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter()][string]$ApplicationPath = (Split-Path -Path $PSScriptRoot -Parent))

    $scriptBlockText = {
        param([string]$Name)
        $strFile = Join-Path -Path $ApplicationPath -ChildPath $Name
        if (Test-Path -LiteralPath $strFile -PathType Leaf) { return [string](Get-Content -LiteralPath $strFile -Raw -Encoding UTF8) }
        ''
    }
    # The header of the start script is the source of the version and the build date.
    $strStart = & $scriptBlockText 'start-deviceinspector.ps1'
    $strVersion = [string][regex]::Match($strStart, '(?m)^\s*Version\s*:\s*([0-9][0-9.]*[0-9])\s*$').Groups[1].Value
    $strUpdated = [string][regex]::Match($strStart, '(?m)^\s*Updated\s*:\s*(\d{4}-\d{2}-\d{2})\s*$').Groups[1].Value
    $strLicense = & $scriptBlockText 'LICENSE'
    $strNotice = & $scriptBlockText 'THIRD-PARTY-NOTICES.md'
    [pscustomobject]@{
        Name         = 'Device Inspector'
        Version      = $strVersion
        BuildDate    = $strUpdated
        LicenseName  = [string]($strLicense -split '\r?\n')[0]
        LicenseText  = $strLicense
        Copyright    = [string][regex]::Match($strLicense, '(?m)^Copyright.*?(?=\r?$)').Value
        Components   = @([regex]::Matches($strNotice, '(?m)^## (.+?)\r?$') | ForEach-Object { $_.Groups[1].Value })
        NoticeText   = $strNotice
        Repository   = $script:hashtableProjectPage['Repository']
        Architecture = 'A PowerShell WPF window on a PowerShell module. The module reads the site with the ConfigurationManager cmdlets and reads and changes a device over WinRM.'
        Runtime      = [pscustomobject]@{
            PowerShell      = [string]$PSVersionTable.PSVersion
            Framework       = [System.Runtime.InteropServices.RuntimeInformation]::FrameworkDescription
            OperatingSystem = [System.Runtime.InteropServices.RuntimeInformation]::OSDescription
            Process         = if ([Environment]::Is64BitProcess) { '64-bit' } else { '32-bit' }
        }
    }
}

function Get-DeviceInspectorPrerequisite {
    # .SYNOPSIS
    # Checks what the application needs on this computer.
    #
    # .PARAMETER ApplicationPath
    # The application folder.
    #
    # .EXAMPLE
    # Get-DeviceInspectorPrerequisite | Where-Object { -not $_.Met }
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter()][string]$ApplicationPath = (Split-Path -Path $PSScriptRoot -Parent))

    [pscustomobject]@{ Name = 'Windows PowerShell 5.1 or Later'; Met = ($PSVersionTable.PSVersion -ge [version]'5.1'); Detail = [string]$PSVersionTable.PSVersion }
    $intRelease = 0
    $objKey = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction SilentlyContinue
    if ($null -ne $objKey) { $intRelease = [int]$objKey.Release }
    # 461808 is the release number of .NET Framework 4.7.2.
    [pscustomobject]@{ Name = '.NET Framework 4.7.2 or Later'; Met = ($intRelease -ge 461808); Detail = ('Release {0}' -f $intRelease) }
    $objConsole = Test-DeviceInspectorConsole
    [pscustomobject]@{ Name = 'Configuration Manager Console'; Met = [bool]$objConsole.Available; Detail = [string]$objConsole.Message }
    $arrMissing = @('MahApps.Metro.dll', 'ControlzEx.dll', 'Microsoft.Xaml.Behaviors.dll' | Where-Object { -not (Test-Path -LiteralPath (Join-Path -Path $ApplicationPath -ChildPath "Lib\$_")) })
    [pscustomobject]@{ Name = 'Application Libraries'; Met = ($arrMissing.Count -eq 0); Detail = ($arrMissing -join ', ') }
}
