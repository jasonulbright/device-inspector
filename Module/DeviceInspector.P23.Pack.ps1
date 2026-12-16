Set-StrictMode -Version Latest

# The pack manifest (pack.json), its settings, the pack tools (inventory, install, check, pack
# folder) and the secrets of pack scripts. The manifest is read only from content that
# DeviceInspector.P23.PackTrust.ps1 returned.

$script:strP23SecretKey = 'HKCU:\Software\DeviceInspector\Secrets'

function Get-DeviceInspectorJsonValue {
    # .SYNOPSIS
    # Returns a property of a JSON object, or the default when it is absent.
    [CmdletBinding()]
    [OutputType([object])]
    param (
        [Parameter(Mandatory = $true)][AllowNull()][object]$InputObject,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter()][object]$Default = $null
    )

    if ($null -ne $InputObject -and $null -ne $InputObject.PSObject.Properties[$Name] -and $null -ne $InputObject.$Name) {
        return $InputObject.$Name
    }
    $Default
}

function ConvertFrom-DeviceInspectorPackText {
    # .SYNOPSIS
    # Decodes the bytes of a pack file as text. A byte order mark wins, else UTF-8.
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][byte[]]$Byte)

    $objMemory = New-Object -TypeName 'System.IO.MemoryStream' -ArgumentList (, $Byte)
    $objReader = New-Object -TypeName 'System.IO.StreamReader' -ArgumentList $objMemory, ([System.Text.Encoding]::UTF8), $true
    try {
        $objReader.ReadToEnd()
    } finally {
        $objReader.Dispose()
    }
}

function ConvertTo-DeviceInspectorPackSetting {
    # .SYNOPSIS
    # Returns the settings of a pack with defaults. A value out of its range is dropped.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter()][AllowNull()][object]$Setting)

    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockText = {
        param($Name, $Pattern)
        $strValue = [string](Get-DeviceInspectorJsonValue -InputObject $Setting -Name $Name -Default '')
        if ($strValue -and $strValue -notmatch $Pattern) {
            $listProblem.Add(('The setting {0} is not valid.' -f $Name))
            return ''
        }
        $strValue
    }
    $scriptBlockNumber = {
        param($Name, $Low, $High, $Default)
        $objValue = Get-DeviceInspectorJsonValue -InputObject $Setting -Name $Name
        if ($null -eq $objValue) { return $Default }
        if (($objValue -isnot [int] -and $objValue -isnot [long]) -or $objValue -lt $Low -or $objValue -gt $High) {
            $listProblem.Add(('The setting {0} must be a number from {1} to {2}.' -f $Name, $Low, $High))
            return $Default
        }
        [int]$objValue
    }
    $strServer = & $scriptBlockText 'siteServer' '^[A-Za-z0-9_.-]{1,255}\z'
    $strCode = & $scriptBlockText 'siteCode' '^[A-Za-z0-9]{3}\z'
    [pscustomobject]@{
        SiteServer                 = $strServer
        SiteCode                   = $strCode
        IsSiteReadOnly             = [bool]($strServer -or $strCode)
        CollectionSuffix           = [string[]]@(Get-DeviceInspectorJsonValue -InputObject $Setting -Name 'collectionSuffixes' -Default @() | Where-Object { [string]$_ -match '^[^\x00-\x1F]{1,64}\z' })
        BatchLimit                 = & $scriptBlockNumber 'batchLimit' 1 1000 50
        ConfirmationTimeoutSeconds = & $scriptBlockNumber 'confirmationTimeoutSeconds' 5 600 60
        ScriptBatchSize            = & $scriptBlockNumber 'scriptBatchSize' 1 64 5
        ScriptTimeoutSeconds       = & $scriptBlockNumber 'scriptTimeoutSeconds' 1 86400 600
        Title                      = & $scriptBlockText 'title' '^[^\x00-\x1F]{1,80}\z'
        Problems                   = $listProblem.ToArray()
    }
}

function ConvertFrom-DeviceInspectorPackManifest {
    # .SYNOPSIS
    # Reads pack.json and its action list from verified content.
    #
    # .DESCRIPTION
    # Properties of pack.json: schemaVersion (1), name, version, settings, auditModule,
    # auditFunction, and actions or actionRegistry (a JSON file of the pack with the actions).
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][pscustomobject]$Pack)

    if (-not $Pack.Files.ContainsKey('pack.json')) { throw 'The pack content is not available.' }
    $objJson = ConvertFrom-Json -InputObject (ConvertFrom-DeviceInspectorPackText -Byte $Pack.Files['pack.json'])
    if ([string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'schemaVersion') -ne '1') { throw 'pack.json has no schemaVersion 1.' }
    $strName = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'name' -Default '')
    if ($strName -notmatch '^[A-Za-z0-9][A-Za-z0-9 _.-]{0,63}\z') { throw 'pack.json has no valid name.' }

    $strRegistry = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'actionRegistry' -Default '')
    if ($strRegistry) {
        if (-not $Pack.Files.ContainsKey($strRegistry)) { throw 'The action registry is not a file of the pack.' }
        $objRegistry = ConvertFrom-Json -InputObject (ConvertFrom-DeviceInspectorPackText -Byte $Pack.Files[$strRegistry])
        # Windows PowerShell returns a JSON array as one object.
        $arrAction = @($objRegistry | ForEach-Object { $_ })
    } else {
        $arrAction = @(Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'actions' -Default @())
    }
    if ($arrAction.Count -gt 500) { throw 'The pack has more than 500 actions.' }
    [pscustomobject]@{
        Name          = $strName
        Version       = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'version' -Default '')
        Settings      = ConvertTo-DeviceInspectorPackSetting -Setting (Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'settings')
        AuditModule   = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'auditModule' -Default '')
        AuditFunction = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'auditFunction' -Default '')
        Actions       = $arrAction
    }
}

function Get-DeviceInspectorPackFolder {
    # .SYNOPSIS
    # Returns the pack folders below the pack root: the root itself, or each folder in it.
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return }
    if (Test-Path -LiteralPath (Join-Path -Path $Path -ChildPath 'pack-content.ps1')) { return $Path }
    Get-ChildItem -LiteralPath $Path -Directory -Force | Where-Object { $_.Name -notmatch '\.(staging|previous)$' } |
        Sort-Object -Property Name | ForEach-Object { $_.FullName }
}

function New-DeviceInspectorPackInventory {
    # .SYNOPSIS
    # Writes pack-content.ps1 for a pack folder and signs it when a certificate is given.
    #
    # .DESCRIPTION
    # Returns the SHA-256 of the inventory. An administrator puts that hash in AllowedPackHashes,
    # or the SHA-256 of the certificate (LeafSha256) in AllowedPublishers.
    #
    # .EXAMPLE
    # New-DeviceInspectorPackInventory -Path C:\Packs\Contoso -Certificate $objCert -TimestampServer http://timestamp.digicert.com
    #
    # # Lists and signs every file of the pack.
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter()][System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate,
        [Parameter()][string]$TimestampServer
    )

    $strRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path).TrimEnd('\')
    $strInventory = Join-Path -Path $strRoot -ChildPath 'pack-content.ps1'
    if (-not (Test-Path -LiteralPath (Join-Path -Path $strRoot -ChildPath 'pack.json'))) { throw 'The folder has no pack.json.' }
    $listLine = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listLine.Add('#deviceinspector-pack 1')
    foreach ($objFile in @(Get-ChildItem -LiteralPath $strRoot -Recurse -File -Force | Sort-Object -Property FullName)) {
        if ($objFile.FullName -eq $strInventory) { continue }
        $strRelative = $objFile.FullName.Substring($strRoot.Length + 1).Replace('\', '/')
        if (-not (Test-DeviceInspectorPackRelativePath -Path $strRelative)) { throw ('The file name "{0}" is not allowed in a pack.' -f $strRelative) }
        $arrByte = [System.IO.File]::ReadAllBytes($objFile.FullName)
        $listLine.Add(('#file {0} {1} {2}' -f (Get-DeviceInspectorBytesHash -Byte $arrByte), $arrByte.Length, $strRelative))
    }
    if (-not $PSCmdlet.ShouldProcess($strInventory, 'Write the pack inventory')) { return }
    [System.IO.File]::WriteAllText($strInventory, (($listLine -join "`r`n") + "`r`n"), (New-Object -TypeName 'System.Text.UTF8Encoding' -ArgumentList $false))
    $strLeaf = ''
    if ($null -ne $Certificate) {
        $hashtableSign = @{ LiteralPath = $strInventory; Certificate = $Certificate; HashAlgorithm = 'SHA256' }
        if ($TimestampServer) { $hashtableSign['TimestampServer'] = $TimestampServer }
        $objSigned = Set-AuthenticodeSignature @hashtableSign
        if ($null -eq $objSigned.SignerCertificate) { throw ('The inventory was not signed: {0}' -f $objSigned.StatusMessage) }
        $strLeaf = Get-DeviceInspectorBytesHash -Byte $Certificate.RawData
    }
    [pscustomobject]@{
        Path            = $strInventory
        InventorySha256 = Get-DeviceInspectorBytesHash -Byte ([System.IO.File]::ReadAllBytes($strInventory))
        FileCount       = $listLine.Count - 1
        Signed          = ($null -ne $Certificate)
        LeafSha256      = $strLeaf
    }
}

function Initialize-DeviceInspectorPackRoot {
    # .SYNOPSIS
    # Creates a pack folder that only administrators and the system can change. Users can read it.
    #
    # .EXAMPLE
    # Initialize-DeviceInspectorPackRoot -Path 'C:\ProgramData\DeviceInspector\Packs'
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([string])]
    param ([Parameter()][string]$Path = (Join-Path -Path $env:ProgramData -ChildPath 'DeviceInspector\Packs'))

    if (-not (Test-DeviceInspectorElevated)) { throw 'Administrator rights are necessary to create the pack folder.' }
    if (-not $PSCmdlet.ShouldProcess($Path, 'Create the protected pack folder')) { return }
    $listFolder = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listFolder.Add($Path)
    # The default root also has a protected parent, so nobody can replace the root.
    if ($Path -eq (Join-Path -Path $env:ProgramData -ChildPath 'DeviceInspector\Packs')) { $listFolder.Insert(0, (Split-Path -Path $Path -Parent)) }
    # A standard user can create folders and junctions below ProgramData. No create and no
    # access list change follows a link or takes over a folder of another account.
    $strOwnSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    foreach ($strFolder in $listFolder) {
        $strRisk = Get-DeviceInspectorFolderRisk -Path $strFolder
        if ($strRisk) { throw ('The pack folder is not created. {0}' -f $strRisk) }
    }
    foreach ($strFolder in $listFolder) {
        $null = [System.IO.Directory]::CreateDirectory($strFolder)
        $strRisk = Get-DeviceInspectorFolderRisk -Path $strFolder -UserSid $strOwnSid
        if ($strRisk) { throw ('The pack folder is not created. {0}' -f $strRisk) }
        $objAcl = New-Object -TypeName 'System.Security.AccessControl.DirectorySecurity'
        $objAcl.SetSecurityDescriptorSddlForm('O:BAD:PAI(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;0x1200a9;;;BU)')
        Set-Acl -LiteralPath $strFolder -AclObject $objAcl
    }
    $Path
}

function Install-DeviceInspectorPack {
    # .SYNOPSIS
    # Installs or replaces a trusted pack in the pack root. The old pack comes back on a failure.
    #
    # .DESCRIPTION
    # The source must pass the trust rules of this computer. The function writes the verified
    # bytes, not a second read of the source, checks the written pack and then swaps it in.
    #
    # .EXAMPLE
    # Install-DeviceInspectorPack -Source '\\server\share\Contoso'
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter()][string]$PackRoot
    )

    $objSource = Read-DeviceInspectorPackContent -Path $Source -SkipPathCheck
    if (-not $objSource.Trusted) { throw ('The pack is not installed. {0}' -f $objSource.Reason) }
    $strName = (ConvertFrom-DeviceInspectorPackManifest -Pack $objSource).Name.TrimEnd(' ', '.')
    $objRoot = Get-DeviceInspectorPackRoot -PackRoot $PackRoot
    if ($objRoot.Problem) { throw ('The pack is not installed. {0}' -f $objRoot.Problem) }
    $strRoot = $objRoot.Path
    $strTarget = Join-Path -Path $strRoot -ChildPath $strName
    if (-not $PSCmdlet.ShouldProcess($strTarget, 'Install the pack')) { return }
    if (-not (Test-Path -LiteralPath $strRoot -PathType Container)) { $null = Initialize-DeviceInspectorPackRoot -Path $strRoot }
    # The root and the folders above it, before any write.
    $strRisk = Test-DeviceInspectorPackPath -PackRoot $strRoot -Path $strRoot
    if ($strRisk) { throw ('The pack is not installed. {0}' -f $strRisk) }
    $strStaging = '{0}.staging' -f $strTarget
    $strPrevious = '{0}.previous' -f $strTarget
    foreach ($strOld in $strStaging, $strPrevious) {
        if (Test-Path -LiteralPath $strOld) { throw ('The folder "{0}" is left from an earlier install. Check it and delete it.' -f $strOld) }
    }
    $boolReplaced = Test-Path -LiteralPath $strTarget
    try {
        $null = [System.IO.Directory]::CreateDirectory($strStaging)
        foreach ($strRelative in @($objSource.Files.Keys)) {
            $strFile = Join-Path -Path $strStaging -ChildPath $strRelative.Replace('/', '\')
            $null = [System.IO.Directory]::CreateDirectory((Split-Path -Path $strFile -Parent))
            [System.IO.File]::WriteAllBytes($strFile, $objSource.Files[$strRelative])
        }
        [System.IO.File]::WriteAllBytes((Join-Path -Path $strStaging -ChildPath 'pack-content.ps1'), $objSource.InventoryBytes)
        $objStaged = Read-DeviceInspectorPackContent -Path $strStaging
        if (-not $objStaged.Trusted) { throw $objStaged.Reason }
        if ($boolReplaced) { [System.IO.Directory]::Move($strTarget, $strPrevious) }
        [System.IO.Directory]::Move($strStaging, $strTarget)
    } catch {
        if ((Test-Path -LiteralPath $strPrevious) -and -not (Test-Path -LiteralPath $strTarget)) { [System.IO.Directory]::Move($strPrevious, $strTarget) }
        if (Test-Path -LiteralPath $strStaging) { Remove-Item -LiteralPath $strStaging -Recurse -Force -Confirm:$false }
        throw ('The pack is not installed. {0}' -f $_.Exception.Message)
    }
    if (Test-Path -LiteralPath $strPrevious) { Remove-Item -LiteralPath $strPrevious -Recurse -Force -Confirm:$false }
    [pscustomobject]@{ Name = $strName; Path = $strTarget; Replaced = $boolReplaced; InventorySha256 = $objSource.InventorySha256; TrustedBy = $objSource.TrustedBy }
}

function Test-DeviceInspectorPack {
    # .SYNOPSIS
    # Checks a pack folder and returns a report. Nothing of the pack runs.
    #
    # .DESCRIPTION
    # ExitCode 0: passed. 1: the pack has problems. 2: the check did not run.
    # PolicyAbsent checks only the files and the actions, for a pack author. It is refused with
    # administrator rights. The report file must not exist.
    #
    # .EXAMPLE
    # Test-DeviceInspectorPack -Path 'C:\Packs\Contoso'
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter()][string]$ReportPath,
        [Parameter()][switch]$PolicyAbsent
    )

    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $intExit = 0
    $objPack = $null
    $strName = ''
    $intAction = 0
    if ($PolicyAbsent -and (Test-DeviceInspectorElevated)) {
        $listProblem.Add('A check without policy is not allowed with administrator rights.')
        $intExit = 2
    } else {
        $objPack = Read-DeviceInspectorPackContent -Path $Path -ContentOnly:$PolicyAbsent
        if ($objPack.Reason) {
            $listProblem.Add($objPack.Reason)
        } else {
            try {
                $objManifest = ConvertFrom-DeviceInspectorPackManifest -Pack $objPack
                $strName = $objManifest.Name
                foreach ($strProblem in $objManifest.Settings.Problems) { $listProblem.Add($strProblem) }
                $arrEntry = @(ConvertTo-DeviceInspectorPackAction -Pack $objPack -Manifest $objManifest)
                $intAction = @($arrEntry | Where-Object { -not $_.Problem }).Count
                foreach ($objEntry in @($arrEntry | Where-Object { $_.Problem })) { $listProblem.Add($objEntry.Problem) }
            } catch {
                $listProblem.Add($_.Exception.Message)
            }
        }
        if ($listProblem.Count -gt 0) { $intExit = 1 }
    }
    $objReport = [pscustomobject]@{
        Name            = $strName
        Path            = $Path
        Passed          = ($intExit -eq 0)
        ExitCode        = $intExit
        TrustChecked    = -not $PolicyAbsent.IsPresent
        TrustedBy       = $(if ($objPack) { $objPack.TrustedBy } else { '' })
        InventorySha256 = $(if ($objPack) { $objPack.InventorySha256 } else { '' })
        ActionCount     = $intAction
        Problems        = $listProblem.ToArray()
    }
    if ($ReportPath) {
        $strReport = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath)
        $arrByte = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $objReport -Depth 4))
        $objStream = [System.IO.File]::Open($strReport, [System.IO.FileMode]::CreateNew)
        try { $objStream.Write($arrByte, 0, $arrByte.Length) } finally { $objStream.Dispose() }
    }
    $objReport
}

function Set-DeviceInspectorPackSecret {
    # .SYNOPSIS
    # Saves a secret of a pack for this user. Windows encrypts it (DPAPI).
    #
    # .EXAMPLE
    # Set-DeviceInspectorPackSecret -PackName 'Contoso Pack' -Key 'api' -Value (Read-Host -AsSecureString)
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([void])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9][A-Za-z0-9 _.-]{0,63}\z')][string]$PackName,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,64}\z')][string]$Key,
        [Parameter(Mandatory = $true)][securestring]$Value
    )

    $strPath = Join-Path -Path $script:strP23SecretKey -ChildPath $PackName
    if (-not $PSCmdlet.ShouldProcess(('{0} {1}' -f $PackName, $Key), 'Save the secret')) { return }
    if (-not (Test-Path -LiteralPath $strPath)) { $null = New-Item -Path $strPath -Force }
    Set-ItemProperty -LiteralPath $strPath -Name $Key -Value (ConvertFrom-SecureString -SecureString $Value) -Type String
}

function Get-DeviceInspectorPackSecretName {
    # .SYNOPSIS
    # Returns the names of the saved secrets of a pack. It returns no value.
    #
    # .EXAMPLE
    # Get-DeviceInspectorPackSecretName -PackName 'Contoso Pack'
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9][A-Za-z0-9 _.-]{0,63}\z')][string]$PackName)

    $strPath = Join-Path -Path $script:strP23SecretKey -ChildPath $PackName
    if (Test-Path -LiteralPath $strPath) { (Get-Item -LiteralPath $strPath).GetValueNames() | Sort-Object }
}

function Get-DeviceInspectorPackSecret {
    # .SYNOPSIS
    # Returns a saved secret of a pack as a secure string, or nothing.
    #
    # .EXAMPLE
    # Get-DeviceInspectorPackSecret -PackName 'Contoso Pack' -Key 'api'
    [CmdletBinding()]
    [OutputType([securestring])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9][A-Za-z0-9 _.-]{0,63}\z')][string]$PackName,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,64}\z')][string]$Key
    )

    if (@(Get-DeviceInspectorPackSecretName -PackName $PackName) -notcontains $Key) { return }
    $strPath = Join-Path -Path $script:strP23SecretKey -ChildPath $PackName
    ConvertTo-SecureString -String ((Get-Item -LiteralPath $strPath).GetValue($Key))
}

function Remove-DeviceInspectorPackSecret {
    # .SYNOPSIS
    # Deletes a saved secret of a pack. Returns $false when it does not exist.
    #
    # .EXAMPLE
    # Remove-DeviceInspectorPackSecret -PackName 'Contoso Pack' -Key 'api'
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9][A-Za-z0-9 _.-]{0,63}\z')][string]$PackName,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,64}\z')][string]$Key
    )

    if (@(Get-DeviceInspectorPackSecretName -PackName $PackName) -notcontains $Key) { return $false }
    if (-not $PSCmdlet.ShouldProcess(('{0} {1}' -f $PackName, $Key), 'Delete the secret')) { return $false }
    Remove-ItemProperty -LiteralPath (Join-Path -Path $script:strP23SecretKey -ChildPath $PackName) -Name $Key
    $true
}
