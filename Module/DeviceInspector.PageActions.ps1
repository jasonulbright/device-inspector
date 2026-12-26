#Requires -Version 5.1
# Adapters for the window pages of steps P20 to P26. The confirmation flow of the window needs one result shape,
# the action record. Each function here calls the function of its step and returns that record. It adds no change
# of its own. DeviceInspectorCommon.psm1 dot-sources this file.

function Invoke-DeviceInspectorPageCollectionBatch {
    # .SYNOPSIS
    # Adds devices to a collection or removes them, and returns one action record.
    #
    # .DESCRIPTION
    # Calls Invoke-DeviceInspectorCollectionBatch. The record holds the row of each device in ResultRows.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorPageCollectionBatch -ComputerName 'WS01', 'WS02' -SiteServer 'cm01' -SiteCode 'MCM' -CollectionId 'MCM00012' -Operation Add -DryRun
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string[]]$ComputerName,
        [Parameter(Mandatory = $true)][string]$SiteServer,
        [Parameter(Mandatory = $true)][string]$SiteCode,
        [Parameter(Mandatory = $true)][string]$CollectionId,
        [Parameter(Mandatory = $true)][ValidateSet('Add', 'Remove')][string]$Operation,
        [Parameter(Mandatory = $false)][int]$ExpectedResourceId = 0,
        [Parameter(Mandatory = $false)][switch]$DryRun
    )
    process {
        $hashtableBatch = @{
            ComputerName = $ComputerName; SiteServer = $SiteServer; SiteCode = $SiteCode
            CollectionId = $CollectionId; Operation = $Operation; DryRun = $DryRun
        }
        if ($ExpectedResourceId -gt 0) { $hashtableBatch['ExpectedResourceId'] = $ExpectedResourceId }
        $objBatch = Invoke-DeviceInspectorCollectionBatch @hashtableBatch
        $objBatch.Record | Add-Member -NotePropertyName 'ResultRows' -NotePropertyValue @($objBatch.Result) -Force -PassThru
    }
}

function Invoke-DeviceInspectorPageReimageMark {
    # .SYNOPSIS
    # Adds one device to the reimage collection, and returns one action record.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorPageReimageMark -ComputerName 'WS01' -SiteServer 'cm01' -SiteCode 'MCM' -ReimageCollectionId 'MCM00020' -DryRun
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][string]$SiteServer,
        [Parameter(Mandatory = $true)][string]$SiteCode,
        [Parameter(Mandatory = $true)][string]$ReimageCollectionId,
        [Parameter(Mandatory = $false)][int]$ExpectedResourceId = 0,
        [Parameter(Mandatory = $false)][switch]$DryRun
    )
    process {
        $objMark = Set-DeviceInspectorReimageMark -ComputerName $ComputerName -SiteServer $SiteServer -SiteCode $SiteCode `
            -ReimageCollectionId $ReimageCollectionId -ExpectedResourceId $ExpectedResourceId -DryRun:$DryRun
        $objMark.Record
    }
}

function Invoke-DeviceInspectorPageScript {
    # .SYNOPSIS
    # Runs one script on the listed devices and returns one action record.
    #
    # .DESCRIPTION
    # Calls Invoke-DeviceInspectorScript. The record holds the row of each device in ResultRows. The
    # confirmation of the window is the confirmation of a disruptive script. The record holds no script output.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorPageScript -ComputerName 'WS01' -Script $objScript -Policy $objPolicy -DryRun
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string[]]$ComputerName,
        [Parameter(Mandatory = $true)][pscustomobject]$Script,
        [Parameter(Mandatory = $true)][pscustomobject]$Policy,
        [Parameter(Mandatory = $false)][hashtable]$Parameter = @{},
        [Parameter(Mandatory = $false)][switch]$DryRun
    )
    process {
        $objRun = Invoke-DeviceInspectorScript -Script $Script -ComputerName $ComputerName -Policy $Policy -Parameter $Parameter -DryRun:$DryRun -ConfirmDisruptive:(-not $DryRun)
        $arrRow = @($objRun.Results)
        foreach ($objRow in $arrRow) {
            $strText = (@($objRow.PSObject.Properties | Where-Object { $_.Name -in 'Output', 'Errors' } | ForEach-Object Value) | Where-Object { $_ }) -join [Environment]::NewLine
            $objRow | Add-Member -NotePropertyName 'OutputText' -NotePropertyValue $strText -Force
        }
        $boolSucceeded = $objRun.Allowed -and @($arrRow | Where-Object { $_.Status -notin 'Succeeded', 'Planned' }).Count -eq 0
        $objRecord = New-DeviceInspectorActionRecord -Action ('Run script {0}' -f $Script.Name) -ComputerName ($ComputerName -join ', ') `
            -DryRun $DryRun.IsPresent -Succeeded $boolSucceeded -Summary $objRun.Summary `
            -Steps ([string[]]@($arrRow | ForEach-Object { '{0}: {1} {2}' -f $_.ComputerName, $_.Status, $_.Detail }))
        $objRecord | Add-Member -NotePropertyName 'ResultRows' -NotePropertyValue $arrRow -Force -PassThru
    }
}

function Invoke-DeviceInspectorPageCatalogAction {
    # .SYNOPSIS
    # Runs one action of the catalog and returns one action record.
    #
    # .DESCRIPTION
    # Calls Invoke-DeviceInspectorCatalogAction. The confirmation of the window is the confirmation of the
    # action. The output of the action is in OutputText and is not written to the action log.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorPageCatalogAction -ComputerName 'WS01' -ActionId 'builtin.example' -DryRun
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][string]$ActionId,
        [Parameter(Mandatory = $false)][hashtable]$Parameter = @{},
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$PackSha256 = '',
        [Parameter(Mandatory = $false)][switch]$DryRun
    )
    process {
        $objRun = Invoke-DeviceInspectorCatalogAction -ActionId $ActionId -ComputerName $ComputerName -Parameter $Parameter -PackSha256 $PackSha256 `
            -DryRun:$DryRun -Confirmed:(-not $DryRun) -ConfirmDestructive:(-not $DryRun)
        $arrDetail = @(@($objRun.Error, $objRun.AuditError) | Where-Object { $_ } | ForEach-Object { [string]$_ })
        $objRecord = New-DeviceInspectorActionRecord -Action ('Catalog action {0}' -f $objRun.Name) -ComputerName $ComputerName `
            -DryRun $DryRun.IsPresent -Succeeded ($objRun.Status -in 'Succeeded', 'Planned') -Summary ([string]$objRun.Summary) `
            -Steps @() -Detail ([string[]]$arrDetail) `
            -Account (Get-DeviceInspectorActionAccount -Function 'Invoke-DeviceInspectorPageCatalogAction' -ComputerName $ComputerName -Parameter @{ ActionId = $ActionId })
        $strOutput = (@($objRun.Output, $objRun.Error) | Where-Object { $_ }) -join [Environment]::NewLine
        $objRecord | Add-Member -NotePropertyName 'OutputText' -NotePropertyValue $strOutput -Force -PassThru
    }
}

function Invoke-DeviceInspectorPagePackInstall {
    # .SYNOPSIS
    # Checks a pack folder (dry run) or installs it, and returns one action record for this computer.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorPagePackInstall -ComputerName $env:COMPUTERNAME -Source 'C:\Packs\Example' -DryRun
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $false)][switch]$DryRun
    )
    process {
        $hashtableRecord = @{ Action = 'Install action pack'; ComputerName = $ComputerName; DryRun = $DryRun.IsPresent; Steps = @() }
        $hashtableRecord['Account'] = Get-DeviceInspectorActionAccount -Function 'Invoke-DeviceInspectorPagePackInstall'
        try {
            if ($DryRun) {
                $objReport = Test-DeviceInspectorPack -Path $Source
                $strSummary = 'Dry run: the pack passed the check. Nothing was installed.'
                if (-not $objReport.Passed) { $strSummary = 'Dry run: the pack did not pass the check. {0}' -f (@($objReport.Problems) -join ' ') }
                return (New-DeviceInspectorActionRecord @hashtableRecord -Succeeded ([bool]$objReport.Passed) -Summary $strSummary)
            }
            $objPack = Install-DeviceInspectorPack -Source $Source -Confirm:$false
            New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $true -Summary ('The pack {0} is installed.' -f $objPack.Name)
        } catch {
            New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $false -Summary 'The pack was not installed. The action log has the reason.' -Detail @([string]$_.Exception.Message)
        }
    }
}
