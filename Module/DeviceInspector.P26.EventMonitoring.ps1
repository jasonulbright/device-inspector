Set-StrictMode -Version Latest

# Live client events of one device, and the policy behind a download event. Dot-source
# this file in the module. The device sends each event of root\ccm\Events through a
# WMI indication over WinRM. The events wait in the event queue of the runspace that
# started the watch, so one runspace starts, reads and stops a watch. Nothing here
# changes the device.

#region Private helpers

function New-EventWatchSession {
    # .SYNOPSIS
    # Opens the CIM session of a watch.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. It exists so that tests can replace it.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([object])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $false)][AllowNull()][System.Management.Automation.PSCredential]$Credential
    )

    process {
        # A credential of the session is the default. A target that refused the account throws before any attempt.
        $objCredentialUse = Resolve-InspectorCredential -ComputerName $ComputerName -Credential $Credential
        $hashtableSession = @{ ComputerName = $ComputerName; ErrorAction = 'Stop' }
        if ($null -ne $objCredentialUse) {
            $hashtableSession['Credential'] = $objCredentialUse
        }
        # The WinRM options of Set-DeviceInspectorConnectionOption.
        if ($script:intWinRmPort -gt 0) {
            $hashtableSession['Port'] = $script:intWinRmPort
        }
        if ($script:boolWinRmUseSsl) {
            $hashtableSession['SessionOption'] = New-CimSessionOption -UseSsl
        }
        try {
            New-CimSession @hashtableSession
        } catch {
            $exceptionRefused = Register-InspectorCredentialFailure -ComputerName $ComputerName -Credential $objCredentialUse -ErrorRecord $_
            if ($null -ne $exceptionRefused) {
                throw $exceptionRefused
            }
            throw
        }
    }
}

function Register-EventWatchSubscription {
    # .SYNOPSIS
    # Subscribes to the client events of the session.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. It exists so that tests can replace it.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([void])]
    param (
        [Parameter(Mandatory = $true)][object]$CimSession,
        [Parameter(Mandatory = $true)][string]$SourceIdentifier
    )

    process {
        $null = Register-CimIndicationEvent -CimSession $CimSession -Namespace 'root\ccm\Events' -Query 'SELECT * FROM CCM_Event' -SourceIdentifier $SourceIdentifier -ErrorAction Stop
    }
}

function Get-EventWatchManagementPoint {
    # .SYNOPSIS
    # Returns the management point of the device, or an empty text.
    # .NOTES
    # PRIVATE/INTERNAL HELPER.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][object]$CimSession)

    process {
        try {
            $objAuthority = Get-CimInstance -CimSession $CimSession -Namespace 'root\ccm' -ClassName 'SMS_Authority' -ErrorAction Stop | Select-Object -First 1
            if ($null -ne $objAuthority) {
                return [string]$objAuthority.CurrentManagementPoint
            }
        } catch {
            Write-Debug -Message $_.Exception.Message
        }
        ''
    }
}

function Invoke-PolicyBodyRequest {
    # .SYNOPSIS
    # Gets one policy body from a management point, without credentials.
    # .DESCRIPTION
    # The path of the address comes from a device, so the request sends no credential,
    # follows no redirect and reads at most MaximumByte bytes.
    # .NOTES
    # PRIVATE/INTERNAL HELPER. It exists so that tests can replace it.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([byte[]], [System.Array])]
    param (
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $false)][int]$MaximumByte = 10485760
    )

    process {
        $objRequest = [System.Net.WebRequest]::Create($Uri)
        $objRequest.Method = 'GET'
        $objRequest.AllowAutoRedirect = $false
        $objRequest.UseDefaultCredentials = $false
        $objRequest.Timeout = 60000
        $objResponse = $objRequest.GetResponse()
        try {
            if ([int]$objResponse.StatusCode -ne 200) {
                throw ('The management point answered {0}.' -f [int]$objResponse.StatusCode)
            }
            $objStream = $objResponse.GetResponseStream()
            $objMemory = New-Object -TypeName 'System.IO.MemoryStream'
            $arrBuffer = New-Object -TypeName 'byte[]' -ArgumentList 65536
            while (($intRead = $objStream.Read($arrBuffer, 0, $arrBuffer.Length)) -gt 0) {
                $objMemory.Write($arrBuffer, 0, $intRead)
                if ($objMemory.Length -gt $MaximumByte) {
                    throw 'The policy is larger than the limit.'
                }
            }
            , $objMemory.ToArray()
        } finally {
            $objResponse.Close()
        }
    }
}

function ConvertFrom-PolicyByte {
    # .SYNOPSIS
    # Reads policy bytes as text: UTF-16 or UTF-8, with or without a byte order mark.
    # .NOTES
    # PRIVATE/INTERNAL HELPER.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][byte[]]$Byte)

    process {
        if ($Byte.Length -ge 2 -and $Byte[0] -eq 0xFF -and $Byte[1] -eq 0xFE) {
            return [System.Text.Encoding]::Unicode.GetString($Byte, 2, $Byte.Length - 2).TrimEnd([char]0)
        }
        if ($Byte.Length -ge 2 -and $Byte[1] -eq 0) {
            return [System.Text.Encoding]::Unicode.GetString($Byte).TrimEnd([char]0)
        }
        $intStart = 0
        if ($Byte.Length -ge 3 -and $Byte[0] -eq 0xEF -and $Byte[1] -eq 0xBB -and $Byte[2] -eq 0xBF) {
            $intStart = 3
        }
        [System.Text.Encoding]::UTF8.GetString($Byte, $intStart, $Byte.Length - $intStart).TrimEnd([char]0)
    }
}

function ConvertTo-PolicyXmlDocument {
    # .SYNOPSIS
    # Parses policy text. A document type and external references are refused.
    # .NOTES
    # PRIVATE/INTERNAL HELPER.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([System.Xml.XmlDocument], [System.Array])]
    param ([Parameter(Mandatory = $true)][string]$Text)

    process {
        $objSetting = New-Object -TypeName 'System.Xml.XmlReaderSettings'
        $objSetting.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
        $objSetting.XmlResolver = $null
        $objReader = [System.Xml.XmlReader]::Create((New-Object -TypeName 'System.IO.StringReader' -ArgumentList $Text), $objSetting)
        try {
            $objDocument = New-Object -TypeName 'System.Xml.XmlDocument'
            $objDocument.XmlResolver = $null
            $objDocument.Load($objReader)
            , $objDocument
        } finally {
            $objReader.Close()
        }
    }
}

#endregion Private helpers

#region Public functions

function Start-DeviceInspectorClientEventWatch {
    # .SYNOPSIS
    # Starts to collect the client events of a device.
    #
    # .DESCRIPTION
    # Opens a CIM session over WinRM and subscribes to CCM_Event in root\ccm\Events.
    # Read the events with Receive-DeviceInspectorClientEvent and end the watch with
    # Stop-DeviceInspectorClientEventWatch, both in the same runspace.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objWatch = Start-DeviceInspectorClientEventWatch -ComputerName 'WS01'
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, ManagementPoint, SourceIdentifier, CimSession,
    # StartedAt, IsActive.
    #
    # .NOTES
    # Throws when the device does not answer or refuses the subscription. The watch
    # does not report a device that restarts; start it again.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $objSession = New-EventWatchSession -ComputerName $ComputerName -Credential $Credential
        $strSource = 'DeviceInspector.ClientEvent.{0}' -f [guid]::NewGuid().ToString('N')
        try {
            Register-EventWatchSubscription -CimSession $objSession -SourceIdentifier $strSource
        } catch {
            Remove-CimSession -CimSession $objSession -ErrorAction SilentlyContinue
            throw
        }
        [pscustomobject]@{
            ComputerName     = $ComputerName
            ManagementPoint  = Get-EventWatchManagementPoint -CimSession $objSession
            SourceIdentifier = $strSource
            CimSession       = $objSession
            StartedAt        = Get-Date
            IsActive         = $true
        }
    }
}

function Receive-DeviceInspectorClientEvent {
    # .SYNOPSIS
    # Returns the client events that arrived since the last call, oldest first.
    #
    # .DESCRIPTION
    # Each event is returned once. A list that the caller keeps is cleared by the
    # caller; a clear does not touch the watch.
    #
    # .PARAMETER Watch
    # The object of Start-DeviceInspectorClientEventWatch.
    #
    # .EXAMPLE
    # Receive-DeviceInspectorClientEvent -Watch $objWatch
    #
    # .OUTPUTS
    # [pscustomobject] Time (local time of this computer), ClassName, Properties
    # (name and value pairs of the event), IsPolicyDownloadStart, DownloadSource.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][object]$Watch)

    process {
        $arrEvent = @(Get-Event -SourceIdentifier $Watch.SourceIdentifier -ErrorAction SilentlyContinue | Sort-Object -Property EventIdentifier)
        foreach ($objEvent in $arrEvent) {
            $objInstance = $objEvent.SourceEventArgs.NewEvent
            $strClass = [string]$objInstance.CimSystemProperties.ClassName
            $listProperty = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
            $strSource = ''
            foreach ($objProperty in ($objInstance.CimInstanceProperties | Sort-Object -Property Name)) {
                if ($null -eq $objProperty.Value -or $objProperty.Name -in 'TIME_CREATED', 'SECURITY_DESCRIPTOR') {
                    continue
                }
                $strValue = @($objProperty.Value) -join ', '
                if ($objProperty.Name -eq 'DownloadSource') {
                    $strSource = $strValue
                }
                $listProperty.Add([pscustomobject]@{ Name = [string]$objProperty.Name; Value = $strValue })
            }
            Remove-Event -EventIdentifier $objEvent.EventIdentifier -ErrorAction SilentlyContinue
            [pscustomobject]@{
                Time                  = $objEvent.TimeGenerated
                ClassName             = $strClass
                Properties            = $listProperty.ToArray()
                IsPolicyDownloadStart = ($strClass -eq 'CCM_PolicyAgent_PolicyDownloadStarted')
                DownloadSource        = $strSource
            }
        }
    }
}

function Stop-DeviceInspectorClientEventWatch {
    # .SYNOPSIS
    # Ends a watch: removes the subscription, the unread events and the session.
    #
    # .PARAMETER Watch
    # The object of Start-DeviceInspectorClientEventWatch.
    #
    # .EXAMPLE
    # Stop-DeviceInspectorClientEventWatch -Watch $objWatch
    #
    # .OUTPUTS
    # None.
    #
    # .NOTES
    # A second call does nothing. Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([void])]
    param ([Parameter(Mandatory = $true)][object]$Watch)

    process {
        if (-not $Watch.IsActive) {
            return
        }
        Unregister-Event -SourceIdentifier $Watch.SourceIdentifier -ErrorAction SilentlyContinue
        Get-Event -SourceIdentifier $Watch.SourceIdentifier -ErrorAction SilentlyContinue | Remove-Event -ErrorAction SilentlyContinue
        Remove-CimSession -CimSession $Watch.CimSession -ErrorAction SilentlyContinue
        $Watch.IsActive = $false
    }
}

function ConvertTo-DeviceInspectorClientEventText {
    # .SYNOPSIS
    # Returns one event as text, for the clipboard.
    #
    # .PARAMETER ClientEvent
    # One object of Receive-DeviceInspectorClientEvent.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorClientEventText -ClientEvent $objEvent | Set-Clipboard
    #
    # .OUTPUTS
    # [string] A first line with time and class, then one line for each property.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param ([Parameter(Mandatory = $true)][object]$ClientEvent)

    process {
        $arrLine = @('{0:yyyy-MM-dd HH:mm:ss} {1}' -f $ClientEvent.Time, $ClientEvent.ClassName)
        $arrLine += @($ClientEvent.Properties | ForEach-Object { '    {0}: {1}' -f $_.Name, $_.Value })
        $arrLine -join [Environment]::NewLine
    }
}

function Get-DeviceInspectorPolicyBody {
    # .SYNOPSIS
    # Downloads the policy of a download event and returns it as indented XML.
    #
    # .DESCRIPTION
    # The device writes the address as http://<mp>/SMS_MP/.sms_pol?<policy>. The
    # function puts the management point of the watch in that place and gets the
    # policy from this computer, without credentials. It accepts only the policy path
    # of that management point. A compressed body is unpacked. The XML is returned
    # only; nothing is written to disk. A policy body can hold obfuscated values, so
    # treat the text as sensitive.
    #
    # .PARAMETER DownloadSource
    # The DownloadSource value of the event.
    #
    # .PARAMETER ManagementPoint
    # The management point name, from the watch object.
    #
    # .EXAMPLE
    # Get-DeviceInspectorPolicyBody -DownloadSource $objEvent.DownloadSource -ManagementPoint $objWatch.ManagementPoint
    #
    # .OUTPUTS
    # [pscustomobject] Succeeded, Uri, Summary, Xml, Detail.
    #
    # .NOTES
    # A management point that needs a client certificate, and a secret policy that
    # needs a signed request, refuse the download. Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$DownloadSource,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ManagementPoint
    )

    process {
        $scriptBlockResult = {
            param([bool]$boolSucceeded, [string]$strUri, [string]$strSummary, [string]$strXml = '', [string[]]$arrDetail = @())
            [pscustomobject]@{ Succeeded = $boolSucceeded; Uri = $strUri; Summary = $strSummary; Xml = $strXml; Detail = @($arrDetail) }
        }
        $objMatch = [regex]::Match($DownloadSource, '^(?<scheme>https?)://(?<host><mp>|[A-Za-z0-9_.-]+)(?<rest>/SMS_MP/\.sms_pol\?[A-Za-z0-9_{}/.:%-]+)\z', 'IgnoreCase')
        if (-not $objMatch.Success -or ($objMatch.Groups['host'].Value -ne '<mp>' -and $objMatch.Groups['host'].Value -ne $ManagementPoint)) {
            return & $scriptBlockResult $false '' 'The address is not a policy address of the management point. Nothing was requested.'
        }
        $strUri = '{0}://{1}{2}' -f $objMatch.Groups['scheme'].Value.ToLowerInvariant(), $ManagementPoint, $objMatch.Groups['rest'].Value
        try {
            $strText = ConvertFrom-PolicyByte -Byte (Invoke-PolicyBodyRequest -Uri $strUri)
            # A refused request is answered with status 200 and an HTML error page.
            if ($strText -match '^\s*<HTML[\s>]') {
                return & $scriptBlockResult $false $strUri 'The management point refused the policy. A secret policy needs a signed request of the client.'
            }
            $objDocument = ConvertTo-PolicyXmlDocument -Text $strText
            if ($objDocument.DocumentElement.Name -notin 'Policy', 'PolicyXML') {
                return & $scriptBlockResult $false $strUri 'The answer of the management point is not a policy.'
            }
            $objPacked = $objDocument.SelectSingleNode("//*[translate(@Compression,'ZLIB','zlib')='zlib']")
            if ($null -ne $objPacked) {
                # Hex text; the first two bytes are the zlib header before the deflate data.
                $strHex = ($objPacked.InnerText -replace '\s', '').Substring(4)
                $arrByte = New-Object -TypeName 'byte[]' -ArgumentList ([int]($strHex.Length / 2))
                for ($intIndex = 0; $intIndex -lt $arrByte.Length; $intIndex++) {
                    $arrByte[$intIndex] = [Convert]::ToByte($strHex.Substring($intIndex * 2, 2), 16)
                }
                $objSource = New-Object -TypeName 'System.IO.MemoryStream' -ArgumentList (, $arrByte)
                $objInflate = New-Object -TypeName 'System.IO.Compression.DeflateStream' -ArgumentList $objSource, ([System.IO.Compression.CompressionMode]::Decompress)
                $objTarget = New-Object -TypeName 'System.IO.MemoryStream'
                $arrBuffer = New-Object -TypeName 'byte[]' -ArgumentList 65536
                while (($intRead = $objInflate.Read($arrBuffer, 0, $arrBuffer.Length)) -gt 0) {
                    $objTarget.Write($arrBuffer, 0, $intRead)
                    if ($objTarget.Length -gt 10485760) { throw 'The unpacked policy is larger than the limit.' }
                }
                $objDocument = ConvertTo-PolicyXmlDocument -Text (ConvertFrom-PolicyByte -Byte $objTarget.ToArray())
            }
            $objWriterSetting = New-Object -TypeName 'System.Xml.XmlWriterSettings'
            $objWriterSetting.Indent = $true
            $objWriterSetting.OmitXmlDeclaration = $true
            $objBuilder = New-Object -TypeName 'System.Text.StringBuilder'
            $objWriter = [System.Xml.XmlWriter]::Create($objBuilder, $objWriterSetting)
            $objDocument.Save($objWriter)
            $objWriter.Close()
        } catch {
            return & $scriptBlockResult $false $strUri 'The policy was not read from the management point.' '' @($_.Exception.Message)
        }
        & $scriptBlockResult $true $strUri 'The management point returned the policy.' $objBuilder.ToString()
    }
}

#endregion Public functions
