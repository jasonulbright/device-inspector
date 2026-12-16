Set-StrictMode -Version Latest

# Scripts that the person writes in the tool. They are kept in one JSON file as plain text.

function Get-DeviceInspectorScriptStorePath {
    # .SYNOPSIS
    # Returns the default file of the saved scripts.
    #
    # .EXAMPLE
    # Get-DeviceInspectorScriptStorePath
    [CmdletBinding()]
    [OutputType([string])]
    param ()
    Join-Path -Path $env:APPDATA -ChildPath 'DeviceInspector\scripts.json'
}

function Get-DeviceInspectorScriptStoreWarning {
    # .SYNOPSIS
    # Returns the warning about the saved scripts.
    #
    # .EXAMPLE
    # Get-DeviceInspectorScriptStoreWarning
    [CmdletBinding()]
    [OutputType([string])]
    param ()
    'Saved scripts are stored as plain text. Do not put a password or a key in a script.'
}

function Get-DeviceInspectorTextHash {
    # .SYNOPSIS
    # Returns the SHA-256 of a text, as UTF-8 bytes.
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)

    Get-DeviceInspectorBytesHash -Byte ([System.Text.Encoding]::UTF8.GetBytes($Text))
}

function Get-DeviceInspectorSavedScript {
    # .SYNOPSIS
    # Returns the saved scripts, or the one with the given name.
    #
    # .EXAMPLE
    # Get-DeviceInspectorSavedScript -Path $strStore
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][string]$Path = (Get-DeviceInspectorScriptStorePath),
        [Parameter()][string]$Name
    )

    if (-not (Test-Path -LiteralPath $Path)) { return }
    $strJson = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($strJson)) { return }
    # A file that cannot be read throws, so that a save never replaces it with an empty list.
    $objStore = ConvertFrom-Json -InputObject $strJson
    $arrScript = @($objStore.scripts | Where-Object { $null -ne $_ })
    if ($PSBoundParameters.ContainsKey('Name')) {
        $arrScript = @($arrScript | Where-Object { $_.Name -eq $Name })
    }
    $arrScript | Sort-Object -Property Name
}

function Set-DeviceInspectorSavedScriptList {
    # .SYNOPSIS
    # Writes the whole list to the file through a temporary file.
    [CmdletBinding()]
    [OutputType([void])]
    param (
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Script
    )

    $strFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($strFull))
    $strTemp = '{0}.tmp' -f $strFull
    $strJson = ConvertTo-Json -InputObject ([pscustomobject]@{ scripts = @($Script) }) -Depth 4
    [System.IO.File]::WriteAllText($strTemp, $strJson, (New-Object -TypeName 'System.Text.UTF8Encoding' -ArgumentList $false))
    Move-Item -LiteralPath $strTemp -Destination $strFull -Force
}

function Save-DeviceInspectorSavedScript {
    # .SYNOPSIS
    # Saves a script under a name. A script with the same name is replaced.
    #
    # .EXAMPLE
    # Save-DeviceInspectorSavedScript -Path $strStore -Name 'Uptime' -Text 'Get-Uptime'
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][string]$Path = (Get-DeviceInspectorScriptStorePath),
        [Parameter(Mandatory = $true)][ValidatePattern('^[^\x00-\x1F]{1,100}\z')][string]$Name,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text
    )

    $arrAll = @(Get-DeviceInspectorSavedScript -Path $Path)
    $strLastRun = ''
    foreach ($objOld in $arrAll) {
        if ($objOld.Name -eq $Name) { $strLastRun = [string]$objOld.LastRun }
    }
    $objNew = [pscustomobject]@{ Name = $Name; Text = $Text; LastRun = $strLastRun }
    Set-DeviceInspectorSavedScriptList -Path $Path -Script (@($arrAll | Where-Object { $_.Name -ne $Name }) + $objNew)
    $objNew
}

function Set-DeviceInspectorSavedScriptRun {
    # .SYNOPSIS
    # Records the time of the last run of a saved script.
    #
    # .EXAMPLE
    # Set-DeviceInspectorSavedScriptRun -Path $strStore -Name 'Uptime'
    [CmdletBinding()]
    [OutputType([void])]
    param (
        [Parameter()][string]$Path = (Get-DeviceInspectorScriptStorePath),
        [Parameter(Mandatory = $true)][string]$Name
    )

    $arrAll = @(Get-DeviceInspectorSavedScript -Path $Path)
    foreach ($objScript in $arrAll) {
        if ($objScript.Name -eq $Name) {
            $objScript.LastRun = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
        }
    }
    Set-DeviceInspectorSavedScriptList -Path $Path -Script $arrAll
}

function Remove-DeviceInspectorSavedScript {
    # .SYNOPSIS
    # Deletes a saved script. Returns $false when no script has the name.
    #
    # .EXAMPLE
    # Remove-DeviceInspectorSavedScript -Path $strStore -Name 'Uptime'
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter()][string]$Path = (Get-DeviceInspectorScriptStorePath),
        [Parameter(Mandatory = $true)][string]$Name
    )

    $arrAll = @(Get-DeviceInspectorSavedScript -Path $Path)
    $arrKeep = @($arrAll | Where-Object { $_.Name -ne $Name })
    if ($arrKeep.Count -eq $arrAll.Count) { return $false }
    Set-DeviceInspectorSavedScriptList -Path $Path -Script $arrKeep
    $true
}

function Copy-DeviceInspectorSavedScript {
    # .SYNOPSIS
    # Duplicates a saved script under a free name.
    #
    # .EXAMPLE
    # Copy-DeviceInspectorSavedScript -Path $strStore -Name 'Uptime'
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][string]$Path = (Get-DeviceInspectorScriptStorePath),
        [Parameter(Mandatory = $true)][string]$Name
    )

    $objSource = @(Get-DeviceInspectorSavedScript -Path $Path -Name $Name)
    if ($objSource.Count -eq 0) { throw ('No saved script has the name "{0}".' -f $Name) }
    $arrName = @(Get-DeviceInspectorSavedScript -Path $Path | ForEach-Object { $_.Name })
    $strNew = '{0} (copy)' -f $Name
    $intNumber = 2
    while ($arrName -contains $strNew) {
        $strNew = '{0} (copy {1})' -f $Name, $intNumber
        $intNumber++
    }
    Save-DeviceInspectorSavedScript -Path $Path -Name $strNew -Text ([string]$objSource[0].Text)
}

function Export-DeviceInspectorSavedScript {
    # .SYNOPSIS
    # Writes a saved script to a new .ps1 file.
    #
    # .EXAMPLE
    # Export-DeviceInspectorSavedScript -Path $strStore -Name 'Uptime' -Destination 'C:\Temp\Uptime.ps1'
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter()][string]$Path = (Get-DeviceInspectorScriptStorePath),
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][ValidatePattern('\.ps1\z')][string]$Destination,
        [Parameter()][switch]$Force
    )

    $objSource = @(Get-DeviceInspectorSavedScript -Path $Path -Name $Name)
    if ($objSource.Count -eq 0) { throw ('No saved script has the name "{0}".' -f $Name) }
    $strFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
    if ((Test-Path -LiteralPath $strFull) -and -not $Force) { throw ('The file "{0}" exists.' -f $strFull) }
    # A byte order mark keeps the text the same in Windows PowerShell and in PowerShell 7.
    [System.IO.File]::WriteAllText($strFull, [string]$objSource[0].Text, (New-Object -TypeName 'System.Text.UTF8Encoding' -ArgumentList $true))
    $strFull
}

function ConvertTo-DeviceInspectorSavedScriptJson {
    # .SYNOPSIS
    # Returns a saved script as JSON for the clipboard. The script text is replaced by its length and hash.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorSavedScriptJson -Script $objScript
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][pscustomobject]$Script)

    ConvertTo-Json -InputObject ([pscustomobject]@{
            Name       = [string]$Script.Name
            LastRun    = [string]$Script.LastRun
            TextLength = ([string]$Script.Text).Length
            TextSha256 = Get-DeviceInspectorTextHash -Text ([string]$Script.Text)
        })
}
