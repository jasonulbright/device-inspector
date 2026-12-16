Set-StrictMode -Version Latest

# Trust rules of action packs. A pack is a folder with the inventory file pack-content.ps1.
# The inventory holds only comment lines: the length and the SHA-256 of every file of the pack.
# A pack is trusted when the machine policy (HKLM) holds the SHA-256 of the inventory, or when
# the inventory has a valid signature of an allowed publisher. Every file is read once, compared
# with the inventory and then used from memory, so the content that runs is the content that was
# verified. Nothing here runs pack content.

$script:strP23PolicyKey = 'SOFTWARE\Policies\DeviceInspector'
$script:strP23Inventory = 'pack-content.ps1'
$script:strP23InventoryHeader = '#deviceinspector-pack 1'
$script:intP23MaxInventoryBytes = 256KB
$script:intP23MaxFiles = 512
$script:intP23MaxFileBytes = 16MB
$script:intP23MaxTotalBytes = 64MB
# Administrators, SYSTEM, TrustedInstaller.
$script:arrP23TrustedSid = @('S-1-5-32-544', 'S-1-5-18', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
# Every right that changes an object, with the generic write and all rights.
$script:intP23MutationRights = 0x500D0156
# A folder above the pack can allow new siblings, but no delete and no security change.
$script:intP23AncestorRights = 0x100D0040

function Get-DeviceInspectorBytesHash {
    # .SYNOPSIS
    # Returns the SHA-256 of bytes as upper case hex.
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][byte[]]$Byte)

    $objSha = [System.Security.Cryptography.SHA256]::Create()
    try {
        ([System.BitConverter]::ToString($objSha.ComputeHash($Byte))) -replace '-', ''
    } finally {
        $objSha.Dispose()
    }
}

function Test-DeviceInspectorElevated {
    # .SYNOPSIS
    # Returns $true when the process runs with administrator rights.
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    $objIdentity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        (New-Object -TypeName 'System.Security.Principal.WindowsPrincipal' -ArgumentList $objIdentity).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    } finally {
        $objIdentity.Dispose()
    }
}

function ConvertTo-DeviceInspectorPackPolicy {
    # .SYNOPSIS
    # Builds the pack policy from the registry values. A wrong entry disables all packs.
    #
    # .DESCRIPTION
    # AllowedPublishers entries: leaf:<SHA-256 of the signing certificate>[;expires:<UTC date>] or
    # issuer:<SHA-256 of an issuer certificate>;subject:<subject of the signing certificate>[;expires:<UTC date>].
    # AllowedPackHashes entries: <SHA-256 of pack-content.ps1>[;expires:<UTC date>].
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][bool]$Present = $true,
        [Parameter()][bool]$Enabled,
        [Parameter()][bool]$RequireTimestamp,
        [Parameter()][AllowEmptyCollection()][AllowEmptyString()][string[]]$Publisher = @(),
        [Parameter()][AllowEmptyCollection()][AllowEmptyString()][string[]]$PackHash = @()
    )

    $listPublisher = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $listHash = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $scriptBlockPolicy = {
        param([bool]$IsEnabled, [string]$Reason)
        [pscustomobject]@{
            Present          = $Present
            Enabled          = $IsEnabled
            RequireTimestamp = $RequireTimestamp
            Publishers       = $(if ($IsEnabled) { $listPublisher.ToArray() } else { @() })
            PackHashes       = $(if ($IsEnabled) { $listHash.ToArray() } else { @() })
            Reason           = $Reason
        }
    }
    if (-not $Present) { return (& $scriptBlockPolicy $false 'No machine policy exists for action packs.') }

    $scriptBlockExpiry = {
        param([string]$Text)
        $objDate = [datetimeoffset]::MinValue
        $objStyle = [System.Globalization.DateTimeStyles]'AssumeUniversal, AdjustToUniversal'
        if ($Text -notmatch '^\d{4}-\d{2}-\d{2}(T\d{2}:\d{2}(:\d{2})?Z?)?\z' -or
            -not [datetimeoffset]::TryParse($Text, [System.Globalization.CultureInfo]::InvariantCulture, $objStyle, [ref]$objDate)) {
            throw 'expires is not a date'
        }
        $objDate
    }
    try {
        foreach ($strEntry in @($Publisher)) {
            if ([string]::IsNullOrWhiteSpace($strEntry)) { continue }
            $hashtablePart = @{}
            foreach ($strPart in ($strEntry -split ';')) {
                if ([string]::IsNullOrWhiteSpace($strPart)) { continue }
                $intColon = $strPart.IndexOf(':')
                if ($intColon -lt 1) { throw 'a part has no key' }
                $strKey = $strPart.Substring(0, $intColon).Trim().ToLowerInvariant()
                if ($strKey -notin 'leaf', 'issuer', 'subject', 'expires') { throw 'unknown key' }
                if ($hashtablePart.ContainsKey($strKey)) { throw 'a key occurs two times' }
                $hashtablePart[$strKey] = $strPart.Substring($intColon + 1).Trim()
                if (-not $hashtablePart[$strKey]) { throw 'a value is empty' }
            }
            if ($hashtablePart.ContainsKey('leaf') -eq $hashtablePart.ContainsKey('issuer')) { throw 'give leaf or issuer' }
            if ($hashtablePart.ContainsKey('issuer') -ne $hashtablePart.ContainsKey('subject')) { throw 'subject goes with issuer only' }
            $strKind = if ($hashtablePart.ContainsKey('leaf')) { 'leaf' } else { 'issuer' }
            if ($hashtablePart[$strKind] -notmatch '^[0-9A-Fa-f]{64}\z') { throw 'a fingerprint is not 64 hex digits' }
            $objExpires = $null
            if ($hashtablePart.ContainsKey('expires')) { $objExpires = & $scriptBlockExpiry $hashtablePart['expires'] }
            $listPublisher.Add([pscustomobject]@{
                    Kind    = $strKind
                    Sha256  = $hashtablePart[$strKind].ToUpperInvariant()
                    Subject = [string]$hashtablePart['subject']
                    Expires = $objExpires
                })
        }
        foreach ($strEntry in @($PackHash)) {
            if ([string]::IsNullOrWhiteSpace($strEntry)) { continue }
            if ($strEntry -notmatch '^\s*([0-9A-Fa-f]{64})\s*(;\s*expires:\s*(\S+)\s*)?\z') { throw 'a pack hash entry is wrong' }
            $strHash = $Matches[1].ToUpperInvariant()
            $strDate = if ($Matches.ContainsKey(3)) { $Matches[3] } else { '' }
            $objExpires = $null
            if ($strDate) { $objExpires = & $scriptBlockExpiry $strDate }
            $listHash.Add([pscustomobject]@{ Sha256 = $strHash; Expires = $objExpires })
        }
    } catch {
        return (& $scriptBlockPolicy $false ('The machine policy has a wrong entry ({0}). No pack is trusted.' -f $_.Exception.Message))
    }
    if (-not $Enabled) { return (& $scriptBlockPolicy $false 'The machine policy turns action packs off (ExtensionsEnabled).') }
    if ($listPublisher.Count -eq 0 -and $listHash.Count -eq 0) {
        return (& $scriptBlockPolicy $false 'The machine policy allows no publisher and no pack hash.')
    }
    & $scriptBlockPolicy $true ''
}

function Get-DeviceInspectorPackPolicy {
    # .SYNOPSIS
    # Reads the pack policy of this computer from HKLM\SOFTWARE\Policies\DeviceInspector.
    #
    # .DESCRIPTION
    # Values: ExtensionsEnabled (DWORD), RequireTimestamp (DWORD), AllowedPublishers (MULTI_SZ),
    # AllowedPackHashes (MULTI_SZ). Only an administrator can write this key. A setting of the
    # person never widens it. A key that cannot be read disables all packs.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ()

    try {
        $objBase = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        try {
            $objKey = $objBase.OpenSubKey($script:strP23PolicyKey, $false)
            if ($null -eq $objKey) { return (ConvertTo-DeviceInspectorPackPolicy -Present $false) }
            try {
                $objEnabled = $objKey.GetValue('ExtensionsEnabled')
                $objStamp = $objKey.GetValue('RequireTimestamp')
                $arrPublisher = @($objKey.GetValue('AllowedPublishers') | Where-Object { $null -ne $_ })
                $arrHash = @($objKey.GetValue('AllowedPackHashes') | Where-Object { $null -ne $_ })
            } finally {
                $objKey.Dispose()
            }
        } finally {
            $objBase.Dispose()
        }
    } catch {
        return (ConvertTo-DeviceInspectorPackPolicy -Present $true -Enabled $false -Publisher @() -PackHash @('unreadable'))
    }
    ConvertTo-DeviceInspectorPackPolicy -Present $true -Enabled ($objEnabled -is [int] -and $objEnabled -ne 0) -RequireTimestamp ($null -ne $objStamp -and [string]$objStamp -ne '0') -Publisher ([string[]]$arrPublisher) -PackHash ([string[]]$arrHash)
}

function Test-DeviceInspectorPackSecurity {
    # .SYNOPSIS
    # Returns why the owner and access list of one file or folder are not safe, or an empty text.
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][System.Security.AccessControl.RawSecurityDescriptor]$Descriptor,
        [Parameter()][switch]$Ancestor,
        [Parameter()][AllowEmptyString()][string]$UserSid = ''
    )

    $arrTrusted = @($script:arrP23TrustedSid)
    if ($UserSid) { $arrTrusted += $UserSid }
    if ($null -eq $Descriptor.Owner -or $arrTrusted -notcontains $Descriptor.Owner.Value) { return 'The owner is not trusted.' }
    if ($null -eq $Descriptor.DiscretionaryAcl) { return 'It has no access list.' }
    $intRight = $script:intP23MutationRights
    if ($Ancestor) { $intRight = $script:intP23AncestorRights }
    foreach ($objAce in $Descriptor.DiscretionaryAcl) {
        # An inherit-only entry gives no right on this object. Each child is checked itself.
        if ([int]$objAce.AceFlags -band [int][System.Security.AccessControl.AceFlags]::InheritOnly) { continue }
        if ($objAce -isnot [System.Security.AccessControl.CommonAce] -or $objAce.IsCallback) { return 'It has an access rule that cannot be checked.' }
        if ($objAce.AceQualifier -eq [System.Security.AccessControl.AceQualifier]::AccessDenied) { continue }
        if ($objAce.AceQualifier -ne [System.Security.AccessControl.AceQualifier]::AccessAllowed) { return 'It has an access rule that cannot be checked.' }
        if (($objAce.AccessMask -band $intRight) -ne 0 -and $arrTrusted -notcontains $objAce.SecurityIdentifier.Value) {
            return 'An account that is not trusted can change it.'
        }
    }
    ''
}

function Get-DeviceInspectorFolderOwner {
    # .SYNOPSIS
    # Returns the owner SID of a folder. It exists so that tests can replace it.
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][string]$Path)

    (Get-Acl -LiteralPath $Path -ErrorAction Stop).GetOwner([System.Security.Principal.SecurityIdentifier]).Value
}

function Get-DeviceInspectorFolderRisk {
    # .SYNOPSIS
    # Returns why an elevated process must not create or change a folder, or an empty text.
    #
    # .DESCRIPTION
    # Refuses a link in any existing part of the path, and an existing folder whose owner is
    # not Administrators, SYSTEM, TrustedInstaller or UserSid.
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter()][AllowEmptyString()][string]$UserSid = ''
    )

    try {
        $strFull = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
        $strCurrent = $strFull
        while ($strCurrent) {
            if (Test-Path -LiteralPath $strCurrent) {
                if ([System.IO.File]::GetAttributes($strCurrent) -band [System.IO.FileAttributes]::ReparsePoint) { return ('"{0}" is a link (reparse point).' -f $strCurrent) }
            }
            $strCurrent = [System.IO.Path]::GetDirectoryName($strCurrent)
        }
        if (Test-Path -LiteralPath $strFull) {
            $strOwner = Get-DeviceInspectorFolderOwner -Path $strFull
            if (@($script:arrP23TrustedSid) + @($UserSid) -notcontains $strOwner) { return ('The owner of "{0}" is not trusted. Check the folder, then delete it or set its owner to Administrators.' -f $strFull) }
        }
        ''
    } catch {
        'The safety of the folder cannot be checked.'
    }
}

function Test-DeviceInspectorPackPath {
    # .SYNOPSIS
    # Returns why a pack file is not safe to use, or an empty text.
    #
    # .DESCRIPTION
    # The file must be on a local NTFS drive, with no link in its path. The pack folder, its
    # files and the folders above it can be changed only by administrators and the system. A
    # process without administrator rights also accepts its own user.
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][string]$PackRoot,
        [Parameter(Mandatory = $true)][string]$Path
    )

    try {
        foreach ($strCheck in $PackRoot, $Path) {
            if ($strCheck -notmatch '^[A-Za-z]:\\[^:\x00-\x1F]*\z') { return 'The path is not a local absolute path.' }
        }
        $strRoot = [System.IO.Path]::GetFullPath($PackRoot).TrimEnd('\')
        $strFull = [System.IO.Path]::GetFullPath($Path)
        if ($strFull.TrimEnd('\') -ne $strRoot -and -not $strFull.StartsWith($strRoot + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return 'The file is not below the pack folder.' }
        $strVolume = [System.IO.Path]::GetPathRoot($strFull)
        $objDrive = New-Object -TypeName 'System.IO.DriveInfo' -ArgumentList $strVolume
        if ($objDrive.DriveType -ne [System.IO.DriveType]::Fixed -or $objDrive.DriveFormat -ne 'NTFS') { return 'A pack must be on a local NTFS drive.' }
        # A SUBST drive is no volume, so it can hide folders that others can change.
        if (@(Get-CimInstance -ClassName 'Win32_Volume' -Filter ("DriveLetter='{0}'" -f $strVolume.Substring(0, 2)) -ErrorAction Stop).Count -ne 1) {
            return 'A pack must be on a local NTFS drive.'
        }
        $strUser = ''
        if (-not (Test-DeviceInspectorElevated)) { $strUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
        $listItem = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listItem.Add($strVolume)
        $strCurrent = $strVolume
        foreach ($strPart in $strFull.Substring($strVolume.Length).Split('\')) {
            $strCurrent = [System.IO.Path]::Combine($strCurrent, $strPart)
            $listItem.Add($strCurrent)
        }
        foreach ($strItem in $listItem) {
            $objAttribute = [System.IO.File]::GetAttributes($strItem)
            if ($objAttribute -band [System.IO.FileAttributes]::ReparsePoint) { return 'The path has a link (reparse point).' }
            $objAcl = Get-Acl -LiteralPath $strItem -ErrorAction Stop
            $objDescriptor = New-Object -TypeName 'System.Security.AccessControl.RawSecurityDescriptor' -ArgumentList $objAcl.GetSecurityDescriptorBinaryForm(), 0
            $boolAncestor = -not ($strItem.TrimEnd('\') -eq $strRoot -or $strItem.StartsWith($strRoot + '\', [System.StringComparison]::OrdinalIgnoreCase))
            $strReason = Test-DeviceInspectorPackSecurity -Descriptor $objDescriptor -Ancestor:$boolAncestor -UserSid $strUser
            if ($strReason) { return ('"{0}" is not safe. {1}' -f $strItem, $strReason) }
        }
        ''
    } catch {
        'The safety of the path cannot be checked.'
    }
}

function Test-DeviceInspectorPackRelativePath {
    # .SYNOPSIS
    # Returns $true for a plain relative file path with "/" and no Windows alias.
    [CmdletBinding()]
    [OutputType([bool])]
    param ([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Path)

    if (-not $Path -or $Path.Length -gt 240 -or $Path -notmatch '^[A-Za-z0-9/._ -]+\z') { return $false }
    foreach ($strPart in $Path.Split('/')) {
        if ($strPart.Length -eq 0 -or $strPart.Length -gt 120 -or $strPart.StartsWith(' ') -or $strPart.EndsWith(' ') -or $strPart.EndsWith('.')) { return $false }
        if ($strPart.Split('.')[0].TrimEnd(' ') -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])\z') { return $false }
    }
    $true
}

function ConvertFrom-DeviceInspectorPackInventory {
    # .SYNOPSIS
    # Reads the file list of an inventory. The inventory is never run.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text)

    $arrLine = @($Text.TrimStart([char]0xFEFF) -split '\r?\n')
    if ($arrLine.Count -eq 0 -or $arrLine[0] -ne $script:strP23InventoryHeader) { throw 'The inventory has no header line.' }
    $objName = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
    $listFile = New-Object -TypeName 'System.Collections.Generic.List[object]'
    [long]$intTotal = 0
    foreach ($strLine in $arrLine) {
        if ($strLine.Length -eq 0) { continue }
        if (-not $strLine.StartsWith('#')) { throw 'The inventory has a line that is not a comment.' }
        if (-not $strLine.StartsWith('#file ')) { continue }
        if ($strLine -notmatch '^#file ([0-9A-F]{64}) (\d{1,9}) (.+)\z') { throw 'The inventory has a wrong file line.' }
        $strHash = $Matches[1]
        $intLength = [long]$Matches[2]
        $strPath = $Matches[3]
        if (-not (Test-DeviceInspectorPackRelativePath -Path $strPath) -or $strPath -eq $script:strP23Inventory) { throw 'The inventory has a wrong file path.' }
        if (-not $objName.Add($strPath)) { throw 'The inventory names a file two times.' }
        $intTotal += $intLength
        if ($intLength -gt $script:intP23MaxFileBytes -or $intTotal -gt $script:intP23MaxTotalBytes) { throw 'The pack is too large.' }
        $listFile.Add([pscustomobject]@{ Path = $strPath; Length = $intLength; Sha256 = $strHash })
        if ($listFile.Count -gt $script:intP23MaxFiles) { throw 'The pack has too many files.' }
    }
    if (-not $objName.Contains('pack.json')) { throw 'The inventory does not list pack.json.' }
    $listFile.ToArray()
}

function Get-DeviceInspectorPackSignature {
    # .SYNOPSIS
    # Returns the signature of the inventory file. It exists so that tests can replace it.
    #
    # .DESCRIPTION
    # ChainSha256 holds the SHA-256 of each certificate above the signing certificate.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][string]$Path)

    $objSignature = Get-AuthenticodeSignature -LiteralPath $Path
    $strLeaf = ''
    $strSubject = ''
    $listChain = New-Object -TypeName 'System.Collections.Generic.List[string]'
    if ($null -ne $objSignature.SignerCertificate) {
        $strLeaf = Get-DeviceInspectorBytesHash -Byte $objSignature.SignerCertificate.RawData
        $strSubject = $objSignature.SignerCertificate.Subject
        $objChain = New-Object -TypeName 'System.Security.Cryptography.X509Certificates.X509Chain'
        try {
            $objChain.ChainPolicy.RevocationMode = [System.Security.Cryptography.X509Certificates.X509RevocationMode]::NoCheck
            $null = $objChain.Build($objSignature.SignerCertificate)
            for ($intIndex = 1; $intIndex -lt $objChain.ChainElements.Count; $intIndex++) {
                $listChain.Add((Get-DeviceInspectorBytesHash -Byte $objChain.ChainElements[$intIndex].Certificate.RawData))
            }
        } finally {
            $objChain.Reset()
        }
    }
    [pscustomobject]@{
        Status      = [string]$objSignature.Status
        LeafSha256  = $strLeaf
        Subject     = $strSubject
        ChainSha256 = $listChain.ToArray()
        Timestamped = ($null -ne $objSignature.TimeStamperCertificate)
    }
}

function Test-DeviceInspectorPackTrust {
    # .SYNOPSIS
    # Decides from the policy, the inventory hash and its signature whether a pack is trusted.
    #
    # .DESCRIPTION
    # AuthoringSha256 is the hash of an unsigned pack that its author tests. It counts only when
    # no machine policy exists, the process has no administrator rights and the folder is not
    # the default pack folder.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][pscustomobject]$Policy,
        [Parameter(Mandatory = $true)][string]$InventorySha256,
        [Parameter(Mandatory = $true)][pscustomobject]$Signature,
        [Parameter()][AllowEmptyString()][string]$AuthoringSha256 = '',
        [Parameter()][bool]$Elevated,
        [Parameter()][bool]$DefaultRoot
    )

    $scriptBlockResult = {
        param([string]$By, [string]$Reason)
        [pscustomobject]@{ Trusted = [bool]$By; TrustedBy = $By; Reason = $Reason }
    }
    if ($Signature.Status -eq 'HashMismatch') { return (& $scriptBlockResult '' 'The inventory does not match its signature.') }
    if (-not $Policy.Present) {
        if ($AuthoringSha256 -and -not $Elevated -and -not $DefaultRoot -and $AuthoringSha256 -eq $InventorySha256) {
            return (& $scriptBlockResult 'Authoring' '')
        }
        return (& $scriptBlockResult '' $Policy.Reason)
    }
    if (-not $Policy.Enabled) { return (& $scriptBlockResult '' $Policy.Reason) }
    $objNow = [datetimeoffset]::UtcNow
    foreach ($objEntry in @($Policy.PackHashes)) {
        if ($objEntry.Sha256 -eq $InventorySha256 -and ($null -eq $objEntry.Expires -or $objEntry.Expires -gt $objNow)) {
            return (& $scriptBlockResult 'Hash' '')
        }
    }
    if ($Signature.Status -eq 'NotSigned') { return (& $scriptBlockResult '' 'The pack is not signed and the machine policy does not hold its hash.') }
    if ($Signature.Status -ne 'Valid') { return (& $scriptBlockResult '' ('The signature of the pack is not valid (status {0}).' -f $Signature.Status)) }
    if ($Policy.RequireTimestamp -and -not $Signature.Timestamped) { return (& $scriptBlockResult '' 'The machine policy requires a timestamp and the signature has none.') }
    foreach ($objEntry in @($Policy.Publishers)) {
        if ($null -ne $objEntry.Expires -and $objEntry.Expires -le $objNow) { continue }
        if ($objEntry.Kind -eq 'leaf' -and $objEntry.Sha256 -eq $Signature.LeafSha256) { return (& $scriptBlockResult 'Signature' '') }
        if ($objEntry.Kind -eq 'issuer' -and $objEntry.Subject -ceq $Signature.Subject -and @($Signature.ChainSha256) -contains $objEntry.Sha256) {
            return (& $scriptBlockResult 'Signature' '')
        }
    }
    & $scriptBlockResult '' 'The machine policy does not allow the publisher of this pack.'
}

function Get-DeviceInspectorPackRoot {
    # .SYNOPSIS
    # Returns the pack folder: the argument, the variable DEVICEINSPECTOR_PACK_ROOT or ProgramData.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter()][string]$PackRoot)

    $strDefault = Join-Path -Path $env:ProgramData -ChildPath 'DeviceInspector\Packs'
    $strPath = $strDefault
    $strSource = 'Default'
    if ($PackRoot) {
        $strPath = $PackRoot
        $strSource = 'Argument'
    } elseif ($env:DEVICEINSPECTOR_PACK_ROOT) {
        $strPath = $env:DEVICEINSPECTOR_PACK_ROOT
        $strSource = 'Environment'
    }
    $strProblem = ''
    try {
        $strPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($strPath).TrimEnd('\')
    } catch {
        $strProblem = 'The pack folder "{0}" cannot be used. {1}' -f $strPath, $_.Exception.Message
    }
    $boolDefault = $strPath -eq $strDefault -or $strPath.StartsWith($strDefault + '\', [System.StringComparison]::OrdinalIgnoreCase)
    [pscustomobject]@{ Path = $strPath; Source = $strSource; IsDefault = $boolDefault; DefaultPath = $strDefault; Problem = $strProblem }
}

function Read-DeviceInspectorPackContent {
    # .SYNOPSIS
    # Reads one pack folder, verifies it and returns its content from memory.
    #
    # .DESCRIPTION
    # Files holds the bytes of each file only when Trusted is $true, or with ContentOnly, which
    # is for the pack tools: it checks structure and hashes and never gives Trusted.
    # SkipPathCheck is for a source folder of an install, whose content is written again.
    #
    # .OUTPUTS
    # [pscustomobject] Path, Trusted, TrustedBy, Reason, InventorySha256, InventoryBytes, Files.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter()][AllowEmptyString()][string]$AuthoringSha256 = '',
        [Parameter()][switch]$ContentOnly,
        [Parameter()][switch]$SkipPathCheck
    )

    $strRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path).TrimEnd('\')
    $objPack = [pscustomobject]@{
        Path = $strRoot; Trusted = $false; TrustedBy = ''; Reason = ''; InventorySha256 = ''; InventoryBytes = $null; Files = @{}
    }
    try {
        $strInventory = Join-Path -Path $strRoot -ChildPath $script:strP23Inventory
        if (-not (Test-Path -LiteralPath $strInventory -PathType Leaf)) { throw 'The folder has no pack-content.ps1.' }
        if (-not $SkipPathCheck -and -not $ContentOnly) {
            $strUnsafe = Test-DeviceInspectorPackPath -PackRoot $strRoot -Path $strInventory
            if ($strUnsafe) { throw $strUnsafe }
        }
        # The open handle refuses writes and deletes, so the signature check sees the bytes that are read.
        $objStream = [System.IO.File]::Open($strInventory, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
        try {
            if ($objStream.Length -gt $script:intP23MaxInventoryBytes) { throw 'The inventory is too large.' }
            $objMemory = New-Object -TypeName 'System.IO.MemoryStream'
            $objStream.CopyTo($objMemory)
            $arrInventory = $objMemory.ToArray()
            $objSignature = Get-DeviceInspectorPackSignature -Path $strInventory
        } finally {
            $objStream.Dispose()
        }
        $objPack.InventorySha256 = Get-DeviceInspectorBytesHash -Byte $arrInventory
        $objPack.InventoryBytes = $arrInventory
        if (-not $ContentOnly) {
            $objRoot = Get-DeviceInspectorPackRoot -PackRoot $strRoot
            $objTrust = Test-DeviceInspectorPackTrust -Policy (Get-DeviceInspectorPackPolicy) -InventorySha256 $objPack.InventorySha256 -Signature $objSignature `
                -AuthoringSha256 $AuthoringSha256 -Elevated (Test-DeviceInspectorElevated) -DefaultRoot $objRoot.IsDefault
            if (-not $objTrust.Trusted) { throw $objTrust.Reason }
        }
        $arrFile = @(ConvertFrom-DeviceInspectorPackInventory -Text ([System.Text.Encoding]::UTF8.GetString($arrInventory)))

        # The folder holds the listed files and nothing else.
        $objListed = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($objFile in $arrFile) { $null = $objListed.Add($objFile.Path) }
        $objQueue = New-Object -TypeName 'System.Collections.Generic.Queue[string]'
        $objQueue.Enqueue($strRoot)
        $intSeen = 0
        while ($objQueue.Count -gt 0) {
            foreach ($objItem in @(Get-ChildItem -LiteralPath $objQueue.Dequeue() -Force -ErrorAction Stop)) {
                if ($objItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { throw 'The pack holds a link (reparse point).' }
                if (++$intSeen -gt (4 * $script:intP23MaxFiles)) { throw 'The pack folder has too many items.' }
                if ($objItem.PSIsContainer) { $objQueue.Enqueue($objItem.FullName); continue }
                $strRelative = $objItem.FullName.Substring($strRoot.Length + 1).Replace('\', '/')
                if ($strRelative -ne $script:strP23Inventory -and -not $objListed.Contains($strRelative)) {
                    throw 'The pack holds a file that the inventory does not list.'
                }
            }
        }

        $hashtableContent = @{}
        foreach ($objFile in $arrFile) {
            $strFile = Join-Path -Path $strRoot -ChildPath $objFile.Path.Replace('/', '\')
            if (-not (Test-Path -LiteralPath $strFile -PathType Leaf)) { throw 'A file of the inventory is missing.' }
            if (-not $SkipPathCheck -and -not $ContentOnly) {
                $strUnsafe = Test-DeviceInspectorPackPath -PackRoot $strRoot -Path $strFile
                if ($strUnsafe) { throw $strUnsafe }
            }
            $objStream = [System.IO.File]::Open($strFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
            try {
                if ($objStream.Length -ne $objFile.Length) { throw ('The file "{0}" does not match the inventory.' -f $objFile.Path) }
                $objMemory = New-Object -TypeName 'System.IO.MemoryStream'
                $objStream.CopyTo($objMemory)
                $arrByte = $objMemory.ToArray()
            } finally {
                $objStream.Dispose()
            }
            if ((Get-DeviceInspectorBytesHash -Byte $arrByte) -ne $objFile.Sha256) { throw ('The file "{0}" does not match the inventory.' -f $objFile.Path) }
            $hashtableContent[$objFile.Path] = $arrByte
        }
        $objPack.Files = $hashtableContent
        if (-not $ContentOnly) {
            $objPack.Trusted = $true
            $objPack.TrustedBy = $objTrust.TrustedBy
        }
    } catch {
        $objPack.Reason = $_.Exception.Message
        $objPack.Files = @{}
    }
    $objPack
}
