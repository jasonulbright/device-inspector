Set-StrictMode -Version Latest

# The script libraries: the organization folder, the folder of the person and the scripts
# that come with the tool. A script is chosen by an entry that holds the SHA-256 of the file.
# The run reads the file once, and runs the text only when the hash is still the same.

$script:strP22ShippedScriptRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Scripts'

function Get-DeviceInspectorScriptFolder {
    # .SYNOPSIS
    # Returns the folder of one script library.
    #
    # .EXAMPLE
    # Get-DeviceInspectorScriptFolder -Tier User
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][ValidateSet('Org', 'User', 'Shipped')][string]$Tier,
        [Parameter()][string]$ScriptPath
    )

    switch ($Tier) {
        'Org' { Join-Path -Path $env:ProgramData -ChildPath 'DeviceInspector\Scripts' }
        'User' {
            if ($ScriptPath) { $ScriptPath } else { Join-Path -Path $env:APPDATA -ChildPath 'DeviceInspector\Scripts' }
        }
        'Shipped' { $script:strP22ShippedScriptRoot }
    }
}

function Get-DeviceInspectorOrgScriptWarning {
    # .SYNOPSIS
    # Returns the warning about the organization library.
    #
    # .EXAMPLE
    # Get-DeviceInspectorOrgScriptWarning
    [CmdletBinding()]
    [OutputType([string])]
    param ()
    'Organization scripts run with the permissions of the account in use on the target. Run only a script that you know.'
}

function Get-DeviceInspectorOrgScriptRisk {
    # .SYNOPSIS
    # Returns why a user without administrator rights could change an organization script, or an empty text.
    #
    # .DESCRIPTION
    # Checks the folder above the library, the library and each folder down to the file: no
    # link, a trusted owner and no write access for other accounts.
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$Path
    )

    try {
        $strRoot = [System.IO.Path]::GetFullPath($Root).TrimEnd('\')
        $listItem = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $strCurrent = [System.IO.Path]::GetFullPath($Path)
        while ($strCurrent -and $strCurrent.Length -ge $strRoot.Length) {
            $listItem.Add($strCurrent)
            $strCurrent = [System.IO.Path]::GetDirectoryName($strCurrent)
        }
        $listItem.Add([System.IO.Path]::GetDirectoryName($strRoot))
        foreach ($strItem in $listItem) {
            if ([System.IO.File]::GetAttributes($strItem) -band [System.IO.FileAttributes]::ReparsePoint) { return ('"{0}" is a link.' -f $strItem) }
            $objAcl = Get-Acl -LiteralPath $strItem -ErrorAction Stop
            $objDescriptor = New-Object -TypeName 'System.Security.AccessControl.RawSecurityDescriptor' -ArgumentList $objAcl.GetSecurityDescriptorBinaryForm(), 0
            $strReason = Test-DeviceInspectorPackSecurity -Descriptor $objDescriptor -Ancestor:($strItem.Length -lt $strRoot.Length)
            if ($strReason) { return ('"{0}" is not safe. {1}' -f $strItem, $strReason) }
        }
        ''
    } catch {
        'The safety of the folder cannot be checked.'
    }
}

function Get-DeviceInspectorSignatureInfo {
    # .SYNOPSIS
    # Returns the signature status and signer of a file. It exists so that tests can replace it.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][string]$Path)

    $objSignature = Get-AuthenticodeSignature -LiteralPath $Path
    $strSigner = ''
    $strThumbprint = ''
    if ($null -ne $objSignature.SignerCertificate) {
        $strSigner = $objSignature.SignerCertificate.Subject
        $strThumbprint = $objSignature.SignerCertificate.Thumbprint
    }
    [pscustomobject]@{ Status = [string]$objSignature.Status; Signer = $strSigner; SignerThumbprint = $strThumbprint }
}

$script:intP22MaxScriptBytes = 4MB

function Read-DeviceInspectorScriptFile {
    # .SYNOPSIS
    # Reads a script file once: text, hash and signature of the same content.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][string]$Path)

    # The open handle refuses writes and deletes, so the signature check sees the bytes that were read.
    $objStream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
    try {
        # A library folder can be a network share. The size is read from the open handle, which no one can write to.
        if ($objStream.Length -gt $script:intP22MaxScriptBytes) { throw ('The file is larger than {0} MB.' -f ($script:intP22MaxScriptBytes / 1MB)) }
        $objMemory = New-Object -TypeName 'System.IO.MemoryStream'
        $objStream.CopyTo($objMemory)
        $arrByte = $objMemory.ToArray()
        $objSignature = Get-DeviceInspectorSignatureInfo -Path $Path
    } finally {
        $objStream.Dispose()
    }
    $objSha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $strHash = ([System.BitConverter]::ToString($objSha.ComputeHash($arrByte))) -replace '-', ''
    } finally {
        $objSha.Dispose()
    }
    # A file without a byte order mark must be valid UTF-8. A replaced character would change
    # what a signed script does.
    $objUtf8 = New-Object -TypeName 'System.Text.UTF8Encoding' -ArgumentList $false, $true
    $objReader = New-Object -TypeName 'System.IO.StreamReader' -ArgumentList (New-Object -TypeName 'System.IO.MemoryStream' -ArgumentList (, $arrByte)), $objUtf8, $true
    try {
        $strText = $objReader.ReadToEnd()
    } catch {
        throw 'The file is not valid UTF-8. Save it as UTF-8 with a byte order mark.'
    } finally {
        $objReader.Dispose()
    }
    [pscustomobject]@{
        Text             = $strText
        Sha256           = $strHash
        Status           = $objSignature.Status
        Signer           = $objSignature.Signer
        SignerThumbprint = $objSignature.SignerThumbprint
    }
}

function Get-DeviceInspectorShippedCatalog {
    # .SYNOPSIS
    # Returns the list of the scripts that come with the tool, keyed by relative path.
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    $hashtableCatalog = @{}
    $strFile = Join-Path -Path (Get-DeviceInspectorScriptFolder -Tier 'Shipped') -ChildPath 'catalog.json'
    if (Test-Path -LiteralPath $strFile) {
        foreach ($objItem in @((Get-Content -LiteralPath $strFile -Raw | ConvertFrom-Json).scripts)) {
            $hashtableCatalog[[string]$objItem.path] = $objItem
        }
    }
    $hashtableCatalog
}

function Get-DeviceInspectorScriptTreeFile {
    # .SYNOPSIS
    # Returns the .ps1 files below a folder. It does not follow links.
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param ([Parameter(Mandatory = $true)][string]$Folder)

    foreach ($objItem in @(Get-ChildItem -LiteralPath $Folder -Force -ErrorAction SilentlyContinue)) {
        if ($objItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
        if ($objItem.PSIsContainer) { Get-DeviceInspectorScriptTreeFile -Folder $objItem.FullName }
        elseif ($objItem.Extension -eq '.ps1') { $objItem }
    }
}

function Get-DeviceInspectorScriptLibrary {
    # .SYNOPSIS
    # Lists the scripts of the libraries. Call it again to scan again.
    #
    # .DESCRIPTION
    # One entry for each .ps1 file. Folder is the sub-folder below the library, for a menu.
    # Status is the signature status of the file. Sha256 identifies the content that the
    # person chose. A shipped entry also has the description and the risk marks of the catalog.
    #
    # .EXAMPLE
    # Get-DeviceInspectorScriptLibrary -Tier Shipped
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][ValidateSet('Org', 'User', 'Shipped')][string[]]$Tier = @('Org', 'User', 'Shipped'),
        [Parameter()][string]$ScriptPath
    )

    foreach ($strTier in $Tier) {
        $strFolder = Get-DeviceInspectorScriptFolder -Tier $strTier -ScriptPath $ScriptPath
        if (-not (Test-Path -LiteralPath $strFolder -PathType Container)) { continue }
        $strRoot = (Get-Item -LiteralPath $strFolder).FullName.TrimEnd('\')
        $hashtableCatalog = @{}
        if ($strTier -eq 'Shipped') { $hashtableCatalog = Get-DeviceInspectorShippedCatalog }
        foreach ($objFile in @(Get-DeviceInspectorScriptTreeFile -Folder $strRoot | Sort-Object -Property FullName)) {
            $strRelative = $objFile.FullName.Substring($strRoot.Length + 1).Replace('\', '/')
            $objCatalog = $hashtableCatalog[$strRelative]
            if ($strTier -eq 'Shipped' -and $null -eq $objCatalog) { continue }
            try {
                $objRead = Read-DeviceInspectorScriptFile -Path $objFile.FullName
            } catch {
                Write-Warning -Message ('The script "{0}" cannot be read.' -f $objFile.FullName)
                continue
            }
            $strFolderName = ''
            if ($strRelative.Contains('/')) { $strFolderName = $strRelative.Substring(0, $strRelative.LastIndexOf('/')) }
            [pscustomobject]@{
                Name             = $objFile.BaseName
                Tier             = $strTier
                Root             = $strRoot
                RelativePath     = $strRelative
                Folder           = $strFolderName
                FullPath         = $objFile.FullName
                Sha256           = $objRead.Sha256
                Status           = $objRead.Status
                Signer           = $objRead.Signer
                SignerThumbprint = $objRead.SignerThumbprint
                ModifiedUtc      = $objFile.LastWriteTimeUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
                Description      = $(if ($objCatalog) { [string]$objCatalog.description } else { '' })
                Changes          = $(if ($objCatalog) { [bool]$objCatalog.changes } else { $true })
                Disruptive       = $(if ($objCatalog) { [bool]$objCatalog.disruptive } else { $false })
                MandatoryParameter = [string[]]@(Get-DeviceInspectorScriptMandatoryParameter -Text $objRead.Text)
            }
        }
    }
}

function New-DeviceInspectorEditorScript {
    # .SYNOPSIS
    # Describes the text of the editor as a script that can run.
    #
    # .EXAMPLE
    # New-DeviceInspectorEditorScript -Name 'Editor' -Text 'Get-Date'
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Text
    )

    [pscustomobject]@{
        Name             = $Name
        Tier             = 'Editor'
        Text             = $Text
        Sha256           = Get-DeviceInspectorTextHash -Text $Text
        Status           = 'NotSigned'
        SignerThumbprint = ''
        Changes          = $true
        Disruptive       = $false
        MandatoryParameter = [string[]]@(Get-DeviceInspectorScriptMandatoryParameter -Text $Text)
    }
}

function Get-DeviceInspectorScriptPreview {
    # .SYNOPSIS
    # Returns the text of a library script, only when the file is still the chosen one.
    #
    # .EXAMPLE
    # Get-DeviceInspectorScriptPreview -Script $objScript
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][pscustomobject]$Script)

    $objRead = Read-DeviceInspectorScriptFile -Path $Script.FullPath
    if ($objRead.Sha256 -ne $Script.Sha256) { throw 'The file changed after it was listed. Scan again.' }
    $objRead.Text
}

function New-DeviceInspectorScriptPolicy {
    # .SYNOPSIS
    # Describes the signing settings that decide which script can run.
    #
    # .EXAMPLE
    # New-DeviceInspectorScriptPolicy -AllowUnsigned
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][switch]$AllowUnsigned,
        [Parameter()][ValidatePattern('^[0-9A-Fa-f]{40}\z')][string[]]$SignerThumbprint = @(),
        [Parameter()][switch]$TrustAnySigner
    )

    [pscustomobject]@{
        AllowUnsigned    = $AllowUnsigned.IsPresent
        SignerThumbprint = @($SignerThumbprint)
        TrustAnySigner   = $TrustAnySigner.IsPresent
    }
}

function Test-DeviceInspectorScriptRun {
    # .SYNOPSIS
    # Decides whether a chosen script can run, and returns the text to run.
    #
    # .DESCRIPTION
    # A library script is read again. The run is refused when the file is not below its
    # library folder, when the content is not the chosen one, or when the signature does not
    # satisfy the policy. A shipped script needs no signature. MultiDevice accepts only a
    # shipped script or a script with a valid signature.
    #
    # .EXAMPLE
    # Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy)
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][pscustomobject]$Script,
        [Parameter(Mandatory = $true)][pscustomobject]$Policy,
        [Parameter()][switch]$MultiDevice
    )

    $scriptBlockNo = { param($strReason) [pscustomobject]@{ Allowed = $false; Reason = $strReason; Text = $null } }
    if ($Script.Tier -eq 'Editor') {
        if ($MultiDevice) { return (& $scriptBlockNo 'A script from the editor runs on one device only. Save it as a signed file in a library.') }
        if ((Get-DeviceInspectorTextHash -Text ([string]$Script.Text)) -ne $Script.Sha256) {
            return (& $scriptBlockNo 'The editor text changed after it was chosen.')
        }
        if (-not $Policy.AllowUnsigned) { return (& $scriptBlockNo 'The settings require a signed script.') }
        return [pscustomobject]@{ Allowed = $true; Reason = ''; Text = [string]$Script.Text }
    }

    $strRoot = [System.IO.Path]::GetFullPath([string]$Script.Root).TrimEnd('\') + '\'
    if ($Script.Tier -eq 'Shipped' -or $Script.Tier -eq 'Org') {
        $strRoot = [System.IO.Path]::GetFullPath((Get-DeviceInspectorScriptFolder -Tier $Script.Tier)).TrimEnd('\') + '\'
    }
    $strFull = [System.IO.Path]::GetFullPath([string]$Script.FullPath)
    if (-not $strFull.StartsWith($strRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        return (& $scriptBlockNo 'The file is not in its library folder.')
    }
    if (-not (Test-Path -LiteralPath $strFull -PathType Leaf)) { return (& $scriptBlockNo 'The file does not exist. Scan again.') }
    try {
        $objRead = Read-DeviceInspectorScriptFile -Path $strFull
    } catch {
        return (& $scriptBlockNo ('The file cannot be read. {0}' -f $_.Exception.Message))
    }
    if ($objRead.Sha256 -ne $Script.Sha256) { return (& $scriptBlockNo 'The file changed after it was chosen. Scan again.') }
    switch ($objRead.Status) {
        'Valid' {
            if ($Script.Tier -ne 'Shipped' -and -not $Policy.TrustAnySigner -and @($Policy.SignerThumbprint) -notcontains $objRead.SignerThumbprint) {
                return (& $scriptBlockNo 'The signer is not a trusted signer of the settings.')
            }
        }
        'NotSigned' {
            if ($Script.Tier -eq 'Org') {
                $strRisk = Get-DeviceInspectorOrgScriptRisk -Root (Get-DeviceInspectorScriptFolder -Tier 'Org') -Path $strFull
                if ($strRisk) { return (& $scriptBlockNo ('An unsigned organization script runs only from a folder that only administrators can change. {0}' -f $strRisk)) }
            }
            if ($Script.Tier -ne 'Shipped') {
                if ($MultiDevice) { return (& $scriptBlockNo 'A run on more than one device needs a signed script.') }
                if (-not $Policy.AllowUnsigned) { return (& $scriptBlockNo 'The script is not signed. The settings require a signed script.') }
            }
        }
        'HashMismatch' { return (& $scriptBlockNo 'The content does not match its signature.') }
        'NotTrusted' { return (& $scriptBlockNo 'This computer does not trust the signer.') }
        default { return (& $scriptBlockNo ('The signature cannot be verified (status {0}).' -f $objRead.Status)) }
    }
    [pscustomobject]@{ Allowed = $true; Reason = ''; Text = $objRead.Text }
}

function Open-DeviceInspectorScriptFolder {
    # .SYNOPSIS
    # Opens a library folder in File Explorer. Creates the folder of the person when it is missing.
    #
    # .DESCRIPTION
    # The organization folder is not created: an administrator manages it.
    #
    # .EXAMPLE
    # Open-DeviceInspectorScriptFolder -Tier User
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidateSet('Org', 'User', 'Shipped')][string]$Tier,
        [Parameter()][string]$ScriptPath
    )

    $strFolder = Get-DeviceInspectorScriptFolder -Tier $Tier -ScriptPath $ScriptPath
    if (-not (Test-Path -LiteralPath $strFolder -PathType Container)) {
        if ($Tier -ne 'User') {
            return [pscustomobject]@{ Opened = $false; Path = $strFolder; Message = 'The folder does not exist. An administrator creates the organization folder.' }
        }
        $null = New-Item -ItemType Directory -Path $strFolder -Force
    }
    Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $strFolder)
    $strMessage = ''
    if ($Tier -eq 'Org') { $strMessage = 'An administrator manages this folder.' }
    [pscustomobject]@{ Opened = $true; Path = $strFolder; Message = $strMessage }
}
