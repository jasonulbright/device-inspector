Set-StrictMode -Version Latest

# The action catalog: the built-in actions and the actions of trusted packs. A run takes an
# action id and typed values only. The pack is read and verified again for each run, and the
# verified text is what runs. A dry run connects to no device and runs no pack content.

$script:listP23History = New-Object -TypeName 'System.Collections.Generic.List[object]'

#region Device script blocks of the built-in actions

# Runs on the device. Starts the scheduled task of the client health check (CcmEval).
$script:scriptBlockP23ClientCheck = {
    $ErrorActionPreference = 'Stop'
    $objTask = Get-ScheduledTask -TaskPath '\Microsoft\Configuration Manager\' -TaskName 'Configuration Manager Health Evaluation'
    Start-ScheduledTask -InputObject $objTask
    'Started the task Configuration Manager Health Evaluation. CcmEval.log shows the result.'
}

# Runs on the device. Deletes cache items with DeleteCacheElement of the client object. As the
# Cache panel does, it keeps an item that persists in the cache or has a reference count above
# 0, and an item without a cache record. It never forces a delete.
$script:scriptBlockP23CacheClear = {
    $ErrorActionPreference = 'Stop'
    $objCache = (New-Object -ComObject 'UIResource.UIResourceMgr').GetCacheInfo()
    $arrRecord = @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CacheInfoEx')
    $arrElement = @($objCache.GetCacheElements())
    $intDeleted = 0
    foreach ($objElement in $arrElement) {
        $strId = ([string]$objElement.CacheElementId).Trim('{}')
        $objRecord = @($arrRecord | Where-Object { ([string]$_.CacheId).Trim('{}') -eq $strId }) | Select-Object -First 1
        if ($null -eq $objRecord) { continue }
        if ([long]$objRecord.ReferenceCount -gt 0 -or [long]$objElement.ReferenceCount -gt 0) { continue }
        if ([long]$objRecord.PersistInCache -ne 0 -or (([uint64]$objRecord.DeploymentFlags -shr 23) -band 0xFFFF) -ne 0) { continue }
        $objCache.DeleteCacheElement([string]$objElement.CacheElementId)
        $intDeleted++
    }
    'Cache items before: {0}. Deleted: {1}. Left: {2}.' -f $arrElement.Count, $intDeleted, @($objCache.GetCacheElements()).Count
}

#endregion

function Get-DeviceInspectorBuiltinAction {
    # .SYNOPSIS
    # Returns the actions that come with the tool.
    #
    # .DESCRIPTION
    # Command names a function of the tool that runs the action. Target names a device block of
    # this file. An action whose command is not loaded is disabled with a reason.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ()

    $arrRow = @(
        , @('machine-policy', 'Refresh machine policy', 'Policy', 'none', 'Invoke-DeviceInspectorPolicyUpdate', '', 'Requests and applies machine policy.')
        , @('user-policy', 'Refresh user policy', 'Policy', 'none', 'Invoke-DeviceInspectorClientAction', 'RequestUserPolicy,EvaluateUserPolicy', 'Requests and applies user policy for each signed-in user.')
        , @('discovery-data', 'Send discovery data record', 'Inventory', 'none', 'Invoke-DeviceInspectorClientAction', 'DiscoveryData', 'Sends the discovery data of the device to the site.')
        , @('hardware-inventory', 'Hardware inventory cycle', 'Inventory', 'none', 'Invoke-DeviceInspectorClientAction', 'HardwareInventory', 'Sends hardware inventory to the site.')
        , @('software-inventory', 'Software inventory cycle', 'Inventory', 'none', 'Invoke-DeviceInspectorClientAction', 'SoftwareInventory', 'Sends software inventory to the site.')
        , @('file-collection', 'Standard file collection cycle', 'Inventory', 'none', 'Invoke-DeviceInspectorClientAction', 'FileCollection', 'Collects files and sends them to the site.')
        , @('application-evaluation', 'Application deployment evaluation', 'Deployment', 'normal', 'Invoke-DeviceInspectorClientAction', 'ApplicationEvaluation', 'Evaluates application deployments. Installs can start.')
        , @('update-scan', 'Software update scan', 'Updates', 'none', 'Invoke-DeviceInspectorClientAction', 'UpdateScan', 'Scans for software updates.')
        , @('update-evaluation', 'Software update deployment evaluation', 'Updates', 'normal', 'Invoke-DeviceInspectorClientAction', 'UpdateEvaluation', 'Evaluates update deployments. Installs can start.')
        , @('restart-client-service', 'Restart CCMExec service', 'Client', 'destructive', 'Invoke-DeviceInspectorClientAction', 'RestartClientService', 'Stops client work that is in progress.')
        , @('client-check', 'Run CcmEval', 'Client', 'normal', '', 'ClientCheck', 'Checks client health. It can remediate.')
        , @('clear-cache', 'Reset CCM client cache', 'Client', 'destructive', '', 'CacheClear', 'Deletes the items of the client cache that are not in use.')
        , @('repair-client', 'Repair CCM client', 'Client', 'destructive', 'Invoke-DeviceInspectorClientAction', 'RepairClient', 'Repairs the client. It is not available during the repair.')
    )
    foreach ($arrValue in $arrRow) {
        [pscustomobject]@{
            Id               = 'builtin.{0}' -f $arrValue[0]
            Name             = $arrValue[1]
            Category         = $arrValue[2]
            Area             = 'Catalog'
            Source           = 'Built-in'
            Tooltip          = $arrValue[6]
            ConfirmationTier = $arrValue[3]
            RunsOn           = 'Target'
            RequiresSession  = $true
            Parameters       = @()
            Command          = $arrValue[4]
            Argument         = $arrValue[5]
            PackPath         = ''
            PackSha256       = ''
            ScriptFile       = ''
            ModuleFile       = ''
            Function         = ''
            Problem          = ''
        }
    }
}

function ConvertTo-DeviceInspectorPackAction {
    # .SYNOPSIS
    # Returns the actions of a verified pack. A wrong action has a Problem and cannot run.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][pscustomobject]$Pack,
        [Parameter(Mandatory = $true)][pscustomobject]$Manifest
    )

    $scriptBlockSlug = { param([string]$Text) ($Text.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-') }
    $strPack = & $scriptBlockSlug $Manifest.Name
    $objSeen = New-Object -TypeName 'System.Collections.Generic.HashSet[string]'
    $intIndex = -1
    foreach ($objJson in @($Manifest.Actions)) {
        $intIndex++
        $strName = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'name' -Default '')
        try {
            if ($strName -notmatch '^[^\x00-\x1F]{1,100}\z') { throw 'it has no valid name' }
            $strCategory = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'category' -Default '')
            if ($strCategory -notmatch '^[^\x00-\x1F]{1,60}\z') { throw 'it has no category' }
            $strScript = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'scriptFile' -Default '')
            $strModule = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'moduleFile' -Default '')
            $strFunction = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'function' -Default '')
            if ([bool]$strScript -eq [bool]$strModule) { throw 'give scriptFile or moduleFile with function' }
            if ($strScript -and ($strScript -notlike '*.ps1' -or -not $Pack.Files.ContainsKey($strScript))) { throw 'scriptFile is not a script of the pack' }
            if ($strModule -and ($strModule -notlike '*.psm1' -or -not $Pack.Files.ContainsKey($strModule))) { throw 'moduleFile is not a module of the pack' }
            if ($strModule -and $strFunction -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,127}\z') { throw 'function is not a valid function name' }
            $strKey = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'id' -Default '')
            if (-not $strKey) {
                $strKey = if ($strScript) { [System.IO.Path]::GetFileNameWithoutExtension($strScript) } else { $strFunction }
            }
            $strId = '{0}.{1}' -f $strPack, (& $scriptBlockSlug $strKey)
            if ($strId -like 'builtin.*' -or -not $objSeen.Add($strId)) { throw 'its id is in use' }
            $strTier = @('none', 'normal', 'destructive') | Where-Object { $_ -eq [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'confirmationTier' -Default 'normal') }
            if (-not $strTier) { throw 'confirmationTier must be none, normal or destructive' }
            $strRunsOn = @('Target', 'Local') | Where-Object { $_ -eq [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'runsOn' -Default 'Target') }
            if (-not $strRunsOn) { throw 'runsOn must be target or local' }
            $strArea = @('Catalog', 'Tools', 'CustomActions', 'AgentActions') | Where-Object { $_ -eq [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'area' -Default 'Catalog') }
            if (-not $strArea) { throw 'area is unknown' }
            $arrParameter = @(Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'parameters' -Default @() |
                    ForEach-Object { ConvertTo-DeviceInspectorParameterDefinition -Parameter $_ })
            if (@($arrParameter | ForEach-Object { $_.Name } | Sort-Object -Unique).Count -ne $arrParameter.Count) { throw 'two parameters have one name' }
            [pscustomobject]@{
                Id               = $strId
                Name             = $strName
                Category         = $strCategory
                Area             = [string]$strArea
                Source           = $Manifest.Name
                Tooltip          = [string](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'tooltip' -Default '')
                ConfirmationTier = [string]$strTier
                RunsOn           = [string]$strRunsOn
                RequiresSession  = [bool](Get-DeviceInspectorJsonValue -InputObject $objJson -Name 'requiresSession' -Default ($strRunsOn -eq 'Target'))
                Parameters       = $arrParameter
                Command          = ''
                Argument         = ''
                PackPath         = $Pack.Path
                PackSha256       = $Pack.InventorySha256
                ScriptFile       = $strScript
                ModuleFile       = $strModule
                Function         = $strFunction
                Problem          = ''
            }
        } catch {
            [pscustomobject]@{ Id = ''; Name = $strName; Problem = 'Action {0} ("{1}") of pack "{2}" is left out: {3}.' -f $intIndex, $strName, $Manifest.Name, $_.Exception.Message.TrimEnd('.') }
        }
    }
}

function Get-DeviceInspectorCatalogSource {
    # .SYNOPSIS
    # Reads and verifies the packs and returns all actions with the pack content in memory.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][string]$PackRoot,
        [Parameter()][AllowEmptyString()][string]$AuthoringSha256 = ''
    )

    $listAction = New-Object -TypeName 'System.Collections.Generic.List[object]'
    foreach ($objAction in @(Get-DeviceInspectorBuiltinAction)) { $listAction.Add($objAction) }
    $listPack = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $hashtablePack = @{}
    $objRoot = Get-DeviceInspectorPackRoot -PackRoot $PackRoot
    $objName = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
    $arrFolder = @()
    if ($objRoot.Problem) { $listProblem.Add($objRoot.Problem) } else { $arrFolder = @(Get-DeviceInspectorPackFolder -Path $objRoot.Path) }
    foreach ($strFolder in $arrFolder) {
        $objPack = Read-DeviceInspectorPackContent -Path $strFolder -AuthoringSha256 $AuthoringSha256
        if (-not $objPack.Trusted) {
            $listProblem.Add(('The pack in "{0}" is not used. {1}' -f $strFolder, $objPack.Reason))
            continue
        }
        try {
            $objManifest = ConvertFrom-DeviceInspectorPackManifest -Pack $objPack
            $strSlug = ($objManifest.Name.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
            if ($strSlug -eq 'builtin' -or -not $objName.Add($strSlug)) { throw 'Another pack has this name.' }
            foreach ($strProblem in $objManifest.Settings.Problems) { $listProblem.Add(('{0}: {1}' -f $objManifest.Name, $strProblem)) }
            foreach ($objAction in @(ConvertTo-DeviceInspectorPackAction -Pack $objPack -Manifest $objManifest)) {
                if ($objAction.Problem) { $listProblem.Add($objAction.Problem) } else { $listAction.Add($objAction) }
            }
            $hashtablePack[$objPack.Path] = [pscustomobject]@{ Pack = $objPack; Manifest = $objManifest }
            $listPack.Add([pscustomobject]@{
                    Name = $objManifest.Name; Version = $objManifest.Version; Path = $objPack.Path; TrustedBy = $objPack.TrustedBy
                    InventorySha256 = $objPack.InventorySha256; Settings = $objManifest.Settings
                })
        } catch {
            $listProblem.Add(('The pack in "{0}" is not used. {1}' -f $strFolder, $_.Exception.Message))
        }
    }
    [pscustomobject]@{
        Root     = $objRoot
        Actions  = $listAction.ToArray()
        Packs    = $listPack.ToArray()
        Problems = $listProblem.ToArray()
        Content  = $hashtablePack
    }
}

function Get-DeviceInspectorDisabledReason {
    # .SYNOPSIS
    # Returns why an action cannot run now, or an empty text.
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][pscustomobject]$Action,
        [Parameter()][AllowEmptyString()][string]$ComputerName = ''
    )

    if ($Action.RequiresSession -and -not $ComputerName) { return 'Connect to a device first.' }
    if ($Action.RunsOn -eq 'Target' -and -not $ComputerName) { return 'Connect to a device first.' }
    if ($Action.Command -and -not (Get-Command -Name $Action.Command -ErrorAction SilentlyContinue)) { return 'This version of the tool does not have this action yet.' }
    ''
}

function Get-DeviceInspectorActionCatalog {
    # .SYNOPSIS
    # Returns the catalog: actions with their disabled reason and tooltip, packs and problems.
    #
    # .PARAMETER Filter
    # Text that the name, the category or the tooltip must contain.
    #
    # .PARAMETER PackRoot
    # The pack folder. The default is DEVICEINSPECTOR_PACK_ROOT or ProgramData\DeviceInspector\Packs.
    #
    # .PARAMETER AuthoringSha256
    # For a pack author only. See Test-DeviceInspectorPackTrust.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorActionCatalog -ComputerName WS01 -Filter inventory).Actions
    #
    # # The inventory actions for WS01.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][AllowEmptyString()][string]$Filter = '',
        [Parameter()][AllowEmptyString()][string]$ComputerName = '',
        [Parameter()][string]$PackRoot,
        [Parameter()][AllowEmptyString()][string]$AuthoringSha256 = ''
    )

    $objSource = Get-DeviceInspectorCatalogSource -PackRoot $PackRoot -AuthoringSha256 $AuthoringSha256
    $arrAction = @($objSource.Actions | Where-Object {
            -not $Filter -or ('{0}{1}{2}{1}{3}' -f $_.Name, "`n", $_.Category, $_.Tooltip).IndexOf($Filter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0
        })
    $arrShown = @(foreach ($objAction in $arrAction) {
            $strDisabled = Get-DeviceInspectorDisabledReason -Action $objAction -ComputerName $ComputerName
            $strTip = "{0}`r`nSource: {1}`r`nId: {2}" -f $objAction.Tooltip, $objAction.Source, $objAction.Id
            if ($strDisabled) { $strTip += "`r`nDisabled: $strDisabled" }
            $objCopy = $objAction | Select-Object -Property *
            $objCopy | Add-Member -NotePropertyName 'Enabled' -NotePropertyValue (-not $strDisabled)
            $objCopy | Add-Member -NotePropertyName 'DisabledReason' -NotePropertyValue $strDisabled
            $objCopy | Add-Member -NotePropertyName 'TooltipText' -NotePropertyValue $strTip.Trim()
            $objCopy
        })
    $strMessage = ''
    if ($arrShown.Count -eq 0) { $strMessage = 'No action matches the filter.' }
    elseif (-not $ComputerName) { $strMessage = 'Connect to a device to run actions on it.' }
    [pscustomobject]@{
        Count    = $arrShown.Count
        Actions  = $arrShown
        Groups   = @($arrShown | Group-Object -Property Area, Category | Sort-Object -Property Name |
                ForEach-Object { [pscustomobject]@{ Area = $_.Group[0].Area; Category = $_.Group[0].Category; Actions = $_.Group } })
        Packs    = $objSource.Packs
        Problems = $objSource.Problems
        Message  = $strMessage
    }
}

function Get-DeviceInspectorPackSetting {
    # .SYNOPSIS
    # Returns the settings of the first trusted pack, or the defaults when no pack is trusted.
    #
    # .EXAMPLE
    # Get-DeviceInspectorPackSetting
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter()][string]$PackRoot)

    $arrPack = @((Get-DeviceInspectorCatalogSource -PackRoot $PackRoot).Packs)
    if ($arrPack.Count -gt 0) { return $arrPack[0].Settings }
    ConvertTo-DeviceInspectorPackSetting -Setting $null
}

function Get-DeviceInspectorActionConfirmText {
    # .SYNOPSIS
    # Returns the confirmation question of an action, or an empty text for the level none.
    #
    # .EXAMPLE
    # Get-DeviceInspectorActionConfirmText -Action $objAction -ComputerName 'WS01'
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][pscustomobject]$Action,
        [Parameter()][AllowEmptyString()][string]$ComputerName = ''
    )

    $strTarget = 'this computer'
    if ($ComputerName -and $Action.RunsOn -eq 'Target') { $strTarget = $ComputerName }
    switch ($Action.ConfirmationTier) {
        'none' { '' }
        'destructive' { 'Run "{0}" on {1}? This action can stop work or delete data. {2}' -f $Action.Name, $strTarget, $Action.Tooltip }
        default { 'Run "{0}" on {1}?' -f $Action.Name, $strTarget }
    }
}

function Get-DeviceInspectorActionHistory {
    # .SYNOPSIS
    # Returns the last 5 catalog runs of this session, newest first.
    #
    # .EXAMPLE
    # Get-DeviceInspectorActionHistory
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ()

    $script:listP23History.ToArray()
}

function Protect-DeviceInspectorPackText {
    # .SYNOPSIS
    # Removes the connection password and values that look like secrets from a text.
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][AllowNull()][string]$Text,
        [Parameter()][System.Management.Automation.PSCredential]$Credential
    )

    $strText = [string]$Text
    if ($null -ne $Credential) {
        $strPassword = $Credential.GetNetworkCredential().Password
        if ($strPassword) { $strText = $strText.Replace($strPassword, '***') }
    }
    Protect-DeviceInspectorScriptText -Text $strText
}

# The fixed text of the child process. It reads one request from standard input, runs the
# script or the module function and writes one result line. Request and result are base64 of
# UTF-8 JSON, so no pack text and no value is on the command line.
$script:strP23ChildBootstrap = @'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# Windows PowerShell 5.1 starts the input with the byte order mark of a UTF-8 console, which
# arrives here as other characters. Only the base64 characters are the request.
$strInput = [System.Console]::In.ReadToEnd() -replace '[^A-Za-z0-9+/=]', ''
$objRequest = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($strInput)) | ConvertFrom-Json
$global:DeviceInspectorTarget = [string]$objRequest.TargetName
$global:DeviceInspectorPack = [string]$objRequest.PackName
$script:listSecret = New-Object 'System.Collections.Generic.List[string]'
$script:strSecretPath = 'HKCU:\Software\DeviceInspector\Secrets\' + $global:DeviceInspectorPack
function global:Get-PackSecret {
    param([Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,64}\z')][string]$Key)
    if (-not (Test-Path -LiteralPath $script:strSecretPath)) { return }
    $strStored = (Get-Item -LiteralPath $script:strSecretPath).GetValue($Key)
    if (-not $strStored) { return }
    $objSecure = ConvertTo-SecureString -String $strStored
    $script:listSecret.Add((New-Object System.Management.Automation.PSCredential('s', $objSecure)).GetNetworkCredential().Password)
    $objSecure
}
function global:Set-PackSecret {
    param([Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,64}\z')][string]$Key, [Parameter(Mandatory = $true)][securestring]$Value)
    if (-not (Test-Path -LiteralPath $script:strSecretPath)) { $null = New-Item -Path $script:strSecretPath -Force }
    Set-ItemProperty -LiteralPath $script:strSecretPath -Name $Key -Value (ConvertFrom-SecureString -SecureString $Value) -Type String
}
function global:Remove-PackSecret {
    param([Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,64}\z')][string]$Key)
    if (Test-Path -LiteralPath $script:strSecretPath) { Remove-ItemProperty -LiteralPath $script:strSecretPath -Name $Key -ErrorAction SilentlyContinue }
}
$strOutput = ''
$strError = ''
try {
    $hashtableParameter = @{}
    if ($null -ne $objRequest.Parameter) {
        foreach ($objProperty in $objRequest.Parameter.PSObject.Properties) { $hashtableParameter[$objProperty.Name] = $objProperty.Value }
    }
    $objBlock = [scriptblock]::Create([string]$objRequest.Text)
    if ([string]$objRequest.Function) {
        $objModule = New-Module -ScriptBlock $objBlock
        $objCommand = $objModule.ExportedFunctions[[string]$objRequest.Function]
        if ($null -eq $objCommand) { throw 'The module does not export the function.' }
        $strOutput = (& $objCommand @hashtableParameter 2>&1 | Out-String -Width 200)
    } else {
        $strOutput = (& $objBlock @hashtableParameter 2>&1 | Out-String -Width 200)
    }
} catch {
    $strError = [string]$_.Exception.Message
}
foreach ($strSecret in $script:listSecret) {
    if ($strSecret) {
        $strOutput = $strOutput.Replace($strSecret, '***')
        $strError = $strError.Replace($strSecret, '***')
    }
}
if ($strOutput.Length -gt 1048576) { $strOutput = $strOutput.Substring(0, 1048576) + "`r`n[output cut]" }
$strJson = ConvertTo-Json -InputObject @{ Output = $strOutput.TrimEnd(); Error = $strError }
[System.Console]::Out.WriteLine('DIRESULT:' + [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($strJson)))
'@

function Invoke-DeviceInspectorPackProcess {
    # .SYNOPSIS
    # Runs verified pack text on this computer in a new PowerShell process.
    #
    # .DESCRIPTION
    # The process gets a short list of environment variables. The variables of this session,
    # its functions and its profile are not there.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter()][AllowEmptyString()][string]$Function = '',
        [Parameter()][hashtable]$Parameter = @{},
        [Parameter()][AllowEmptyString()][string]$TargetName = '',
        [Parameter()][AllowEmptyString()][string]$PackName = '',
        [Parameter()][ValidateRange(1, 86400)][int]$TimeoutSeconds = 600
    )

    $strExe = Join-Path -Path $PSHOME -ChildPath $(if ($PSVersionTable.PSVersion.Major -ge 6) { 'pwsh.exe' } else { 'powershell.exe' })
    $objStart = New-Object -TypeName 'System.Diagnostics.ProcessStartInfo'
    $objStart.FileName = $strExe
    $objStart.Arguments = '-NoProfile -NonInteractive -OutputFormat Text -EncodedCommand {0}' -f [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($script:strP23ChildBootstrap))
    $objStart.UseShellExecute = $false
    $objStart.CreateNoWindow = $true
    $objStart.RedirectStandardInput = $true
    $objStart.RedirectStandardOutput = $true
    $objStart.RedirectStandardError = $true
    $objStart.WorkingDirectory = [System.Environment]::SystemDirectory
    $objStart.EnvironmentVariables.Clear()
    foreach ($strName in 'SystemRoot', 'windir', 'SystemDrive', 'ComSpec', 'PATHEXT', 'TEMP', 'TMP', 'USERPROFILE', 'USERNAME', 'USERDOMAIN',
        'COMPUTERNAME', 'APPDATA', 'LOCALAPPDATA', 'ProgramData', 'ProgramFiles', 'ProgramFiles(x86)', 'CommonProgramFiles', 'ALLUSERSPROFILE', 'PUBLIC', 'NUMBER_OF_PROCESSORS', 'PROCESSOR_ARCHITECTURE') {
        $strValue = [System.Environment]::GetEnvironmentVariable($strName)
        if ($strValue) { $objStart.EnvironmentVariables[$strName] = $strValue }
    }
    $strSystem = [System.Environment]::SystemDirectory
    $objStart.EnvironmentVariables['PATH'] = '{0};{1};{0}\Wbem;{0}\WindowsPowerShell\v1.0' -f $strSystem, $env:SystemRoot

    $strRequest = ConvertTo-Json -Depth 4 -InputObject @{ Text = $Text; Function = $Function; Parameter = $Parameter; TargetName = $TargetName; PackName = $PackName }
    $objProcess = [System.Diagnostics.Process]::Start($objStart)
    try {
        $objOut = $objProcess.StandardOutput.ReadToEndAsync()
        $objErr = $objProcess.StandardError.ReadToEndAsync()
        $objProcess.StandardInput.Write([System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($strRequest)))
        $objProcess.StandardInput.Close()
        # A process that the script started can keep the output open, so the same time limit
        # applies to the output.
        $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
        $boolDone = $objProcess.WaitForExit($TimeoutSeconds * 1000)
        if ($boolDone) {
            $intLeft = [int][math]::Max(0, ($TimeoutSeconds * 1000) - $objWatch.ElapsedMilliseconds)
            $boolDone = [System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($objOut, $objErr), $intLeft)
        }
        if (-not $boolDone) {
            Stop-DeviceInspectorProcessTree -ProcessId $objProcess.Id -StartTime $objProcess.StartTime
            return [pscustomobject]@{ Succeeded = $false; Output = ''; Error = 'No result in {0} seconds. The process and the processes that it started were stopped.' -f $TimeoutSeconds }
        }
        $strLine = @($objOut.Result -split '\r?\n' | Where-Object { $_.StartsWith('DIRESULT:') }) | Select-Object -Last 1
        if (-not $strLine) {
            return [pscustomobject]@{ Succeeded = $false; Output = ''; Error = ('The process returned no result (exit code {0}). {1}' -f $objProcess.ExitCode, $objErr.Result.Trim()).Trim() }
        }
        $objResult = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($strLine.Substring(9))) | ConvertFrom-Json
        [pscustomobject]@{ Succeeded = (-not $objResult.Error); Output = [string]$objResult.Output; Error = [string]$objResult.Error }
    } finally {
        $objProcess.Dispose()
    }
}

function Stop-DeviceInspectorProcessTree {
    # .SYNOPSIS
    # Stops a process and the processes that it started, also when the first one ended.
    [CmdletBinding()]
    [OutputType([void])]
    param (
        [Parameter(Mandatory = $true)][int]$ProcessId,
        [Parameter(Mandatory = $true)][datetime]$StartTime
    )

    # A child started after its parent. This skips a process with a reused parent ID.
    foreach ($objChild in @(Get-CimInstance -ClassName 'Win32_Process' -Filter ('ParentProcessId = {0}' -f $ProcessId) -ErrorAction SilentlyContinue)) {
        if ($objChild.CreationDate -ge $StartTime.AddSeconds(-1)) {
            Stop-DeviceInspectorProcessTree -ProcessId $objChild.ProcessId -StartTime $objChild.CreationDate
        }
    }
    $objProcess = Get-Process -Id $ProcessId -ErrorAction SilentlyContinue
    if ($objProcess -and $objProcess.StartTime -ge $StartTime.AddSeconds(-1)) { Stop-Process -Id $ProcessId -Force -ErrorAction SilentlyContinue }
}

function Invoke-DeviceInspectorPackTarget {
    # .SYNOPSIS
    # Runs verified pack text on a device over WinRM. It exists so that tests can replace it.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter()][AllowEmptyString()][string]$Function = '',
        [Parameter()][hashtable]$Parameter = @{},
        [Parameter()][System.Management.Automation.PSCredential]$Credential,
        [Parameter()][ValidateRange(1, 86400)][int]$TimeoutSeconds = 600
    )

    $scriptBlockRun = {
        param ($ScriptText, $FunctionName, $ScriptParameter)
        $ErrorActionPreference = 'Stop'
        $hashtableSplat = @{}
        foreach ($strKey in @($ScriptParameter.Keys)) { $hashtableSplat[$strKey] = $ScriptParameter[$strKey] }
        $objBlock = [scriptblock]::Create($ScriptText)
        if ($FunctionName) {
            $objModule = New-Module -ScriptBlock $objBlock
            $objCommand = $objModule.ExportedFunctions[$FunctionName]
            if ($null -eq $objCommand) { throw 'The module does not export the function.' }
            & $objCommand @hashtableSplat | Out-String -Width 200
        } else {
            & $objBlock @hashtableSplat | Out-String -Width 200
        }
    }
    $hashtableInvoke = @{ ComputerName = $ComputerName; ScriptBlock = $scriptBlockRun; ArgumentList = @($Text, $Function, $Parameter); AsJob = $true }
    if ($null -ne $Credential) { $hashtableInvoke['Credential'] = $Credential }
    $objJob = Invoke-InspectorRemoteCommand -Argument $hashtableInvoke
    try {
        if ($null -eq (Wait-Job -Job $objJob -Timeout $TimeoutSeconds)) {
            Stop-Job -Job $objJob
            return [pscustomobject]@{ Succeeded = $false; Output = ''; Error = 'No result in {0} seconds. Inspect the device to see its state.' -f $TimeoutSeconds }
        }
        $arrError = @()
        $strOutput = (@(Receive-Job -Job $objJob -ErrorAction SilentlyContinue -ErrorVariable arrError) -join '').TrimEnd()
        $arrMessage = @($arrError | ForEach-Object { [string]$_.Exception.Message })
        foreach ($objChild in $objJob.ChildJobs) {
            if ($null -ne $objChild.JobStateInfo.Reason) { $arrMessage += [string]$objChild.JobStateInfo.Reason.Message }
        }
        # A refused logon shows when the job ends. The target is recorded, so no other attempt is made.
        $exceptionRefused = Test-InspectorCredentialJob -Job $objJob -ComputerName $ComputerName -Credential $Credential
        if ($null -ne $exceptionRefused) { $arrMessage = @([string]$exceptionRefused.Message) }
        if ($strOutput.Length -gt 1MB) { $strOutput = $strOutput.Substring(0, 1MB) + "`r`n[output cut]" }
        [pscustomobject]@{
            Succeeded = ($objJob.State -eq 'Completed' -and $arrMessage.Count -eq 0)
            Output    = $strOutput
            Error     = (@($arrMessage | Select-Object -Unique) -join "`r`n")
        }
    } finally {
        Remove-Job -Job $objJob -Force
    }
}

function Invoke-DeviceInspectorCatalogAction {
    # .SYNOPSIS
    # Runs one catalog action.
    #
    # .DESCRIPTION
    # Takes the id of an action and typed parameter values. It reads the packs again and runs
    # only verified content. The level normal needs Confirmed, the level destructive needs
    # ConfirmDestructive. A dry run states what would run and connects to no device.
    #
    # .PARAMETER PackSha256
    # The PackSha256 of the action that the person chose. The run is refused when the pack
    # changed after that.
    #
    # .PARAMETER LogPath
    # The action log file. It holds the operator, the target, the action, the parameter names
    # and the outcome. It holds no value and no output.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorCatalogAction -ActionId builtin.machine-policy -ComputerName WS01 -DryRun
    #
    # # Nothing runs.
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[a-z0-9-]+\.[a-z0-9-]+\z')][string]$ActionId,
        [Parameter()][ValidatePattern('^[A-Za-z0-9_.-]{0,255}\z')][string]$ComputerName = '',
        [Parameter()][hashtable]$Parameter = @{},
        [Parameter()][switch]$DryRun,
        [Parameter()][switch]$Confirmed,
        [Parameter()][switch]$ConfirmDestructive,
        [Parameter()][string]$PackRoot,
        [Parameter()][AllowEmptyString()][string]$PackSha256 = '',
        [Parameter()][AllowEmptyString()][string]$AuthoringSha256 = '',
        [Parameter()][System.Management.Automation.PSCredential]$Credential,
        [Parameter()][ValidateRange(1, 86400)][int]$TimeoutSeconds = 600,
        [Parameter()][string]$LogPath
    )

    $objSource = Get-DeviceInspectorCatalogSource -PackRoot $PackRoot -AuthoringSha256 $AuthoringSha256
    $objAction = @($objSource.Actions | Where-Object { $_.Id -ceq $ActionId }) | Select-Object -First 1
    $strRunId = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $objStart = [System.Diagnostics.Stopwatch]::StartNew()

    $strReason = ''
    $hashtableValue = @{}
    $strName = $ActionId
    if ($null -eq $objAction) {
        $strReason = 'The catalog has no action with this id. A pack that is not trusted gives no actions.'
    } else {
        $strName = $objAction.Name
        $strReason = Get-DeviceInspectorDisabledReason -Action $objAction -ComputerName $ComputerName
        if (-not $strReason -and $PackSha256 -and $PackSha256 -ne $objAction.PackSha256) { $strReason = 'The pack changed after the action was chosen.' }
        if (-not $strReason) {
            $objCheck = Test-DeviceInspectorParameterValue -Definition @($objAction.Parameters) -Value $Parameter -LocalPath:($objAction.RunsOn -eq 'Local')
            $hashtableValue = $objCheck.Values
            if (-not $objCheck.Valid) { $strReason = $objCheck.Errors -join ' ' }
        }
        if (-not $strReason -and -not $DryRun) {
            if ($objAction.ConfirmationTier -eq 'destructive' -and -not $ConfirmDestructive) { $strReason = 'This action can stop work or delete data. Confirm that first.' }
            elseif ($objAction.ConfirmationTier -eq 'normal' -and -not $Confirmed) { $strReason = 'Confirm the action first.' }
        }
    }

    $strLogName = 'Catalog action {0}' -f $ActionId
    $strLogTarget = if ($ComputerName) { $ComputerName } else { [System.Environment]::MachineName }
    $scriptBlockLog = {
        param([string]$Outcome, [string]$Summary)
        $objRecord = New-DeviceInspectorActionRecord -Action $strLogName -ComputerName $strLogTarget -DryRun $DryRun.IsPresent -Succeeded ($Outcome -eq 'OK') `
            -Outcome $Outcome -ActionId $strRunId -Summary $Summary -Steps ([string[]]@($hashtableValue.Keys | Sort-Object | ForEach-Object { "Parameter: $_" })) `
            -Account (Get-DeviceInspectorActionAccount -Function 'Invoke-DeviceInspectorCatalogAction' -ComputerName $ComputerName -Parameter @{ RunsOn = [string]$(if ($null -ne $objAction) { $objAction.RunsOn }) } -Credential $Credential)
        if ($LogPath) { $null = Write-DeviceInspectorActionLog -Path $LogPath -Result $objRecord }
        $objRecord
    }

    $strStatus = 'Blocked'
    $strSummary = $strReason
    $strOutput = ''
    $strError = ''
    if (-not $strReason -and $DryRun) {
        $strStatus = 'Planned'
        $strSummary = 'Dry run: would run "{0}" from {1}. Nothing ran.' -f $strName, $objAction.Source
    } elseif (-not $strReason) {
        $null = & $scriptBlockLog 'STARTED' ('Start "{0}".' -f $strName)
        try {
            if ($objAction.Command) {
                $arrArgument = @($objAction.Argument -split ',' | Where-Object { $_ })
                if ($arrArgument.Count -eq 0) { $arrArgument = @('') }
                $arrResult = @(foreach ($strArgument in $arrArgument) {
                        $hashtableRun = @{ ComputerName = $ComputerName }
                        if ($strArgument) { $hashtableRun['Name'] = $strArgument }
                        if ($null -ne $Credential) { $hashtableRun['Credential'] = $Credential }
                        $objRun = & $objAction.Command @hashtableRun
                        $objRun
                        if (-not $objRun.Succeeded) { break }
                    })
                $boolDone = @($arrResult | Where-Object { -not $_.Succeeded }).Count -eq 0
                $strOutput = (@($arrResult | ForEach-Object { @($_.Summary) + @($_.Steps) }) -join "`r`n")
            } elseif ($ActionId -like 'builtin.*') {
                $strBlock = (Get-Variable -Name ('scriptBlockP23{0}' -f $objAction.Argument) -Scope Script).Value.ToString()
                $objRun = Invoke-DeviceInspectorPackTarget -ComputerName $ComputerName -Text $strBlock -Credential $Credential -TimeoutSeconds $TimeoutSeconds
                $boolDone = $objRun.Succeeded
                $strOutput = $objRun.Output
                $strError = $objRun.Error
            } else {
                $objContent = $objSource.Content[$objAction.PackPath]
                $strFile = if ($objAction.ScriptFile) { $objAction.ScriptFile } else { $objAction.ModuleFile }
                $hashtableCode = @{
                    Text           = ConvertFrom-DeviceInspectorPackText -Byte $objContent.Pack.Files[$strFile]
                    Function       = $(if ($objAction.ModuleFile) { $objAction.Function } else { '' })
                    Parameter      = $hashtableValue
                    TimeoutSeconds = $TimeoutSeconds
                }
                if ($objAction.RunsOn -eq 'Local') {
                    $objRun = Invoke-DeviceInspectorPackProcess @hashtableCode -TargetName $ComputerName -PackName $objContent.Manifest.Name
                } else {
                    $objRun = Invoke-DeviceInspectorPackTarget @hashtableCode -ComputerName $ComputerName -Credential $Credential
                }
                $boolDone = $objRun.Succeeded
                $strOutput = $objRun.Output
                $strError = $objRun.Error
            }
        } catch {
            $boolDone = $false
            $strError = [string]$_.Exception.Message
        }
        $strStatus = if ($boolDone) { 'Succeeded' } else { 'Failed' }
        $strSummary = if ($boolDone) { '"{0}" ran.' -f $strName } else { '"{0}" failed. Inspect the target to see its state.' -f $strName }
        $strOutput = Protect-DeviceInspectorPackText -Text $strOutput -Credential $Credential
        $strError = Protect-DeviceInspectorPackText -Text $strError -Credential $Credential
    }

    $strOutcome = if ($strStatus -in 'Succeeded', 'Planned') { 'OK' } else { 'FAILED' }
    $objRecord = & $scriptBlockLog $strOutcome $strSummary

    # The audit module of a pack gets each entry of its own actions. A failure does not change
    # the result of the action.
    $strAuditError = ''
    if ($null -ne $objAction -and $objAction.PackPath -and $strStatus -in 'Succeeded', 'Failed') {
        $objContent = $objSource.Content[$objAction.PackPath]
        $objManifest = $objContent.Manifest
        if ($objManifest.AuditModule -and $objManifest.AuditFunction -and $objContent.Pack.Files.ContainsKey($objManifest.AuditModule)) {
            $hashtableEntry = @{
                Time = $objRecord.StartedAt; Operator = $objRecord.Account; Target = $strLogTarget
                ActionId = $ActionId; RunId = $strRunId; Outcome = $strStatus
            }
            $objAudit = Invoke-DeviceInspectorPackProcess -Text (ConvertFrom-DeviceInspectorPackText -Byte $objContent.Pack.Files[$objManifest.AuditModule]) `
                -Function $objManifest.AuditFunction -Parameter @{ Entry = $hashtableEntry } -TargetName $ComputerName -PackName $objManifest.Name -TimeoutSeconds 60
            if (-not $objAudit.Succeeded) { $strAuditError = 'The audit module of the pack failed: {0}' -f (Protect-DeviceInspectorPackText -Text $objAudit.Error) }
        }
    }

    $objResult = [pscustomobject]@{
        RunId        = $strRunId
        ActionId     = $ActionId
        Name         = $strName
        ComputerName = $strLogTarget
        Status       = $strStatus
        Summary      = $strSummary
        Output       = $strOutput
        Error        = $strError
        AuditError   = $strAuditError
        DryRun       = $DryRun.IsPresent
    }
    if (-not $DryRun) {
        $script:listP23History.Insert(0, [pscustomobject]@{
                Status  = $strStatus
                Label   = $strName
                Time    = [datetime]::Now
                Detail  = $strSummary
                Seconds = [math]::Round($objStart.Elapsed.TotalSeconds, 1)
            })
        while ($script:listP23History.Count -gt 5) { $script:listP23History.RemoveAt(5) }
    }
    $objResult
}
