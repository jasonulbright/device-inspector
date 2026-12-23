Set-StrictMode -Version Latest

# The public RuckZuck catalog, read only. Dot-source this file in the module. The
# catalog is third-party text from an online service: it is shown, never run. There
# is no install in this file: a RuckZuck package is a script from that service, and no
# publisher of it can be verified. DeviceInspector.P28.RuckZuckInstall.ps1 runs the client
# of the device and never runs service text.

$script:strRuckZuckCatalogUri = 'https://ruckzuck.tools/rest/v2/getcatalog'
$script:intRuckZuckMaxCatalogBytes = 20MB

#region Private helpers

function Invoke-RuckZuckCatalogRequest {
    # .SYNOPSIS
    # Gets the catalog text. No credential and no data about a device is sent.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. It exists so that tests can replace it.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param ()

    process {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $objRequest = [System.Net.HttpWebRequest][System.Net.WebRequest]::Create($script:strRuckZuckCatalogUri)
        $objRequest.Timeout = 60000
        $objRequest.ReadWriteTimeout = 60000
        $objRequest.UserAgent = 'DeviceInspector'
        $objRequest.MaximumAutomaticRedirections = 3
        $objRequest.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate
        $objResponse = $objRequest.GetResponse()
        try {
            if ($objResponse.ResponseUri.Scheme -ne 'https') { throw 'The catalog answer did not come over https.' }
            if ($objResponse.ContentLength -gt $script:intRuckZuckMaxCatalogBytes) { throw 'The catalog answer is larger than the limit.' }
            $objStream = $objResponse.GetResponseStream()
            try {
                Read-RuckZuckBoundedText -Stream $objStream -MaxBytes $script:intRuckZuckMaxCatalogBytes
            } finally {
                $objStream.Dispose()
            }
        } finally {
            $objResponse.Dispose()
        }
    }
}

function Read-RuckZuckBoundedText {
    # .SYNOPSIS
    # Reads a stream as UTF-8 text and stops with an error when it holds more bytes than the limit.
    # .NOTES
    # PRIVATE/INTERNAL HELPER.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][System.IO.Stream]$Stream,
        [Parameter(Mandatory = $true)][ValidateRange(1, 2147483647)][int]$MaxBytes
    )

    process {
        $objMemory = New-Object -TypeName 'System.IO.MemoryStream'
        try {
            $arrBuffer = New-Object -TypeName 'byte[]' -ArgumentList 65536
            while (($intRead = $Stream.Read($arrBuffer, 0, $arrBuffer.Length)) -gt 0) {
                if ($objMemory.Length + $intRead -gt $MaxBytes) { throw 'The catalog answer is larger than the limit.' }
                $objMemory.Write($arrBuffer, 0, $intRead)
            }
            # The service sends text/plain; the bytes are read as UTF-8.
            [System.Text.Encoding]::UTF8.GetString($objMemory.ToArray()).TrimStart([char]0xFEFF)
        } finally {
            $objMemory.Dispose()
        }
    }
}

function ConvertTo-RuckZuckText {
    # .SYNOPSIS
    # Returns one catalog value as plain text without control characters.
    # .NOTES
    # PRIVATE/INTERNAL HELPER.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][object]$Entry,
        [Parameter(Mandatory = $true)][string]$Name
    )

    process {
        $objProperty = $Entry.PSObject.Properties[$Name]
        if ($null -eq $objProperty -or $null -eq $objProperty.Value) {
            return ''
        }
        ([string]$objProperty.Value -replace '[\p{Cc}\p{Cf}]+', ' ').Trim()
    }
}

function Test-RuckZuckWebAddress {
    # .SYNOPSIS
    # Tells whether a text is an absolute https address without a user name.
    # .NOTES
    # PRIVATE/INTERNAL HELPER.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([bool])]
    param ([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value)

    process {
        $objUri = $null
        if ($Value -match '[\s"]' -or -not [uri]::TryCreate($Value, [System.UriKind]::Absolute, [ref]$objUri)) {
            return $false
        }
        ($objUri.Scheme -eq 'https') -and [string]::IsNullOrEmpty($objUri.UserInfo)
    }
}

function Start-RuckZuckBrowser {
    # .SYNOPSIS
    # Opens a checked web address in the default browser.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. It exists so that tests can replace it.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([void])]
    param ([Parameter(Mandatory = $true)][string]$Uri)

    process {
        Start-Process -FilePath $Uri -ErrorAction Stop
    }
}

#endregion Private helpers

#region Public functions

function Get-DeviceInspectorRuckZuckCatalog {
    # .SYNOPSIS
    # Reads the RuckZuck software catalog from ruckzuck.tools.
    #
    # .DESCRIPTION
    # Call it only when the user asks for the catalog. The service limits the number
    # of requests for each minute, so keep the result and filter it locally.
    #
    # .EXAMPLE
    # $arrCatalog = Get-DeviceInspectorRuckZuckCatalog
    #
    # .OUTPUTS
    # [pscustomobject] ProductName, ShortName, Manufacturer, ProductVersion,
    # Description, Downloads, Categories, ProductUrl, IconHash, Modified.
    #
    # .NOTES
    # Throws when the service does not answer or the answer is not a catalog.
    # ProductUrl is empty when the service gives no https address. The answer is read up to 20 MB.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ()

    process {
        $strText = Invoke-RuckZuckCatalogRequest
        if (-not $strText.TrimStart().StartsWith('[')) {
            throw 'The answer of the service is not a catalog.'
        }
        # Windows PowerShell 5.1 returns a JSON array as one object.
        $arrEntry = ConvertFrom-Json -InputObject $strText -ErrorAction Stop
        foreach ($objEntry in @($arrEntry)) {
            $strName = ConvertTo-RuckZuckText -Entry $objEntry -Name 'ProductName'
            if (-not $strName) {
                continue
            }
            $strUrl = ConvertTo-RuckZuckText -Entry $objEntry -Name 'ProductURL'
            if (-not (Test-RuckZuckWebAddress -Value $strUrl)) {
                $strUrl = ''
            }
            $arrCategory = @()
            if ($null -ne $objEntry.PSObject.Properties['Categories']) {
                $arrCategory = @($objEntry.Categories | Where-Object { $_ } | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
            }
            $intDownload = [long]0
            $null = [long]::TryParse((ConvertTo-RuckZuckText -Entry $objEntry -Name 'Downloads'), [ref]$intDownload)
            [pscustomobject]@{
                ProductName    = $strName
                ShortName      = ConvertTo-RuckZuckText -Entry $objEntry -Name 'ShortName'
                Manufacturer   = ConvertTo-RuckZuckText -Entry $objEntry -Name 'Manufacturer'
                ProductVersion = ConvertTo-RuckZuckText -Entry $objEntry -Name 'ProductVersion'
                Description    = ConvertTo-RuckZuckText -Entry $objEntry -Name 'Description'
                Downloads      = $intDownload
                Categories     = [string[]]$arrCategory
                ProductUrl     = $strUrl
                IconHash       = ConvertTo-RuckZuckText -Entry $objEntry -Name 'IconHash'
                Modified       = ConvertTo-RuckZuckText -Entry $objEntry -Name 'ModifyDate'
            }
        }
    }
}

function Select-DeviceInspectorRuckZuckPackage {
    # .SYNOPSIS
    # Filters catalog entries by a search text and a category.
    #
    # .PARAMETER Catalog
    # The entries of Get-DeviceInspectorRuckZuckCatalog.
    #
    # .PARAMETER Text
    # Matched in the short name, product name, manufacturer and description. Empty
    # matches all. Wildcard characters are literal.
    #
    # .PARAMETER Category
    # Keep the entries of this category. Empty matches all.
    #
    # .EXAMPLE
    # Select-DeviceInspectorRuckZuckPackage -Catalog $arrCatalog -Text '7-zip'
    #
    # .OUTPUTS
    # [pscustomobject] The matching entries.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Catalog,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$Text = '',
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$Category = ''
    )

    process {
        $strPattern = [regex]::Escape($Text.Trim())
        foreach ($objEntry in $Catalog) {
            if ($Category -and $objEntry.Categories -notcontains $Category) {
                continue
            }
            if (-not $strPattern -or $objEntry.ShortName -match $strPattern -or $objEntry.ProductName -match $strPattern -or $objEntry.Manufacturer -match $strPattern -or $objEntry.Description -match $strPattern) {
                $objEntry
            }
        }
    }
}

function Get-DeviceInspectorRuckZuckCategory {
    # .SYNOPSIS
    # Groups catalog entries by category. An entry is in each of its categories.
    #
    # .PARAMETER Catalog
    # The entries of Get-DeviceInspectorRuckZuckCatalog.
    #
    # .EXAMPLE
    # Get-DeviceInspectorRuckZuckCategory -Catalog $arrCatalog
    #
    # .OUTPUTS
    # [pscustomobject] Category (empty for entries with none), Count, Packages.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Catalog)

    process {
        $hashtableGroup = @{}
        foreach ($objEntry in $Catalog) {
            $arrName = @($objEntry.Categories)
            if ($arrName.Count -eq 0) { $arrName = @('') }
            foreach ($strName in $arrName) {
                if (-not $hashtableGroup.ContainsKey($strName)) {
                    $hashtableGroup[$strName] = New-Object -TypeName 'System.Collections.Generic.List[object]'
                }
                $hashtableGroup[$strName].Add($objEntry)
            }
        }
        foreach ($strName in ($hashtableGroup.Keys | Sort-Object)) {
            [pscustomobject]@{ Category = $strName; Count = $hashtableGroup[$strName].Count; Packages = $hashtableGroup[$strName].ToArray() }
        }
    }
}

function Open-DeviceInspectorRuckZuckProductPage {
    # .SYNOPSIS
    # Opens the product web page of a catalog entry in the browser of this computer.
    #
    # .PARAMETER Package
    # One entry of Get-DeviceInspectorRuckZuckCatalog.
    #
    # .PARAMETER DryRun
    # Return the address only.
    #
    # .EXAMPLE
    # Open-DeviceInspectorRuckZuckProductPage -Package $objPackage -DryRun
    #
    # .OUTPUTS
    # [string] The address, or an empty text when the entry has none.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][object]$Package,
        [Parameter(Mandatory = $false)][switch]$DryRun
    )

    process {
        $strUrl = [string]$Package.ProductUrl
        if (-not (Test-RuckZuckWebAddress -Value $strUrl)) {
            return ''
        }
        if (-not $DryRun) {
            Start-RuckZuckBrowser -Uri $strUrl
        }
        $strUrl
    }
}

#endregion Public functions
