Set-StrictMode -Version Latest

# The groups of the navigation pane (O-004). A group has a header and the views under it. The window keeps the views in
# this order, so the Tab order is the order on the screen. A group is collapsed or expanded; the view on screen stays
# visible in a collapsed group. The saved list of collapsed groups may be missing or wrong: then the default applies.
#
# The groups follow Client Center for Configuration Manager Clients (Monitoring, Inventory, Software Distribution and
# Agent Settings) and the pages of the cm-client-ops console. Names are Title Case (D-103). A view name is the name of
# its sidebar button in start-deviceinspector.ps1. Home stands above the groups and is in none.

$script:arrP27NavigationGroup = @(
    [pscustomobject]@{
        Name    = 'Devices'
        Key     = 'Devices'
        View    = [string[]]@('Device list', 'Device', 'Device Details', 'Collections', 'Device Lookup', 'Report')
        Tooltip = 'Show or hide the pages that find a device and show its details, collections and report.'
    }
    [pscustomobject]@{
        Name    = 'Inventory'
        Key     = 'Inventory'
        View    = [string[]]@('Applications', 'Updates', 'Client Updates', 'Baselines', 'WMI Browser')
        Tooltip = 'Show or hide the pages for installed software, updates, compliance baselines and the WMI data of the device.'
    }
    [pscustomobject]@{
        Name    = 'Software Distribution'
        Key     = 'SoftwareDistribution'
        View    = [string[]]@('Deployments', 'User Applications', 'Execution History', 'Maintenance Windows', 'App-V 4.6', 'RuckZuck')
        Tooltip = 'Show or hide the pages for deployments, user applications, execution history, maintenance windows, App-V and RuckZuck.'
    }
    [pscustomobject]@{
        Name    = 'Monitoring'
        Key     = 'Monitoring'
        View    = [string[]]@('Services', 'Processes', 'Logs', 'Status Messages', 'Event Monitoring')
        Tooltip = 'Show or hide the pages that watch services, processes, logs, status messages and client events.'
    }
    [pscustomobject]@{
        Name    = 'Client Agent'
        Key     = 'ClientAgent'
        View    = [string[]]@('Health', 'Problems', 'Client Actions', 'Cache', 'Maintenance', 'Endpoint Protection')
        Tooltip = 'Show or hide the pages for client health, client actions, the client cache, client maintenance and endpoint protection.'
    }
    [pscustomobject]@{
        Name    = 'Tools'
        Key     = 'Tools'
        View    = [string[]]@('Remote Access', 'Scripts', 'Action Catalog', 'Tools', 'Program Update')
        Tooltip = 'Show or hide the pages for remote access, scripts, the action catalog, the remote and admin tools and the program update.'
    }
)

# The group that is open when no list is saved: the first one, where the Device page is.
$script:arrP27NavigationDefaultOpen = @('Devices')

function Get-DeviceInspectorNavigationGroup {
    # .SYNOPSIS
    # Returns the groups of the navigation pane, in the order of the screen.
    #
    # .DESCRIPTION
    # Each group has Name (Title Case), Key (the name with no space, the end of the control names), View (the names of its
    # views, in Tab order) and Tooltip. Home is in no group.
    #
    # .EXAMPLE
    # Get-DeviceInspectorNavigationGroup | ForEach-Object { $_.Name }
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject[]]
    #
    # .NOTES
    # Positional parameters: none.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ()

    foreach ($objGroup in $script:arrP27NavigationGroup) {
        [pscustomobject]@{ Name = $objGroup.Name; Key = $objGroup.Key; View = [string[]]@($objGroup.View); Tooltip = $objGroup.Tooltip }
    }
}

function Get-DeviceInspectorNavigationCollapsed {
    # .SYNOPSIS
    # Returns the names of the groups that are collapsed.
    #
    # .DESCRIPTION
    # Reads NavCollapsedGroups of the settings. A missing value, a value that is not a list of names, and a list with no
    # known group name give the default: every group is collapsed except Devices. An empty list is valid and means that
    # every group is expanded. A name of no group is dropped. A name in another case gets the case of the group.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .EXAMPLE
    # Get-DeviceInspectorNavigationCollapsed -Settings $hashtablePrefs
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string[]]
    #
    # .NOTES
    # Positional parameters: none.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string[]], [object[]], [System.Array])]
    param (
        [Parameter(Mandatory = $true)][AllowNull()][hashtable]$Settings
    )

    $arrAll = @($script:arrP27NavigationGroup | ForEach-Object { $_.Name })
    $arrDefault = [string[]]@($arrAll | Where-Object { $script:arrP27NavigationDefaultOpen -notcontains $_ })
    if ($null -eq $Settings -or -not $Settings.ContainsKey('NavCollapsedGroups') -or $null -eq $Settings['NavCollapsedGroups']) { return $arrDefault }
    $objSaved = $Settings['NavCollapsedGroups']
    if ($objSaved -isnot [string] -and $objSaved -isnot [System.Collections.IEnumerable]) { return $arrDefault }
    $arrSaved = @($objSaved)
    if (@($arrSaved | Where-Object { $_ -isnot [string] }).Count -gt 0) { return $arrDefault }
    $listName = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($strSaved in $arrSaved) {
        $strKnown = @($arrAll | Where-Object { $_ -eq $strSaved.Trim() }) | Select-Object -First 1
        if ($strKnown -and -not $listName.Contains($strKnown)) { $listName.Add($strKnown) }
    }
    if ($arrSaved.Count -gt 0 -and $listName.Count -eq 0) { return $arrDefault }
    $arrAll | Where-Object { $listName.Contains($_) }
}

function Set-DeviceInspectorNavigationCollapsed {
    # .SYNOPSIS
    # Collapses or expands one group in the settings and returns the names of the collapsed groups.
    #
    # .DESCRIPTION
    # Starts from the list that Get-DeviceInspectorNavigationCollapsed gives, so a missing value becomes the default plus
    # this change. The caller saves the settings.
    #
    # .PARAMETER Settings
    # The preferences hashtable.
    #
    # .PARAMETER Name
    # The name of a group.
    #
    # .PARAMETER Collapsed
    # $true to collapse the group, $false to expand it.
    #
    # .EXAMPLE
    # Set-DeviceInspectorNavigationCollapsed -Settings $hashtablePrefs -Name 'Monitoring' -Collapsed $false
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string[]]
    #
    # .NOTES
    # Positional parameters: none.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string[]], [object[]], [System.Array])]
    param (
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][bool]$Collapsed
    )

    $arrAll = @($script:arrP27NavigationGroup | ForEach-Object { $_.Name })
    $strGroup = @($arrAll | Where-Object { $_ -eq $Name.Trim() }) | Select-Object -First 1
    if (-not $strGroup) { throw ('"{0}" is not a navigation group.' -f $Name) }
    $arrNow = @(Get-DeviceInspectorNavigationCollapsed -Settings $Settings)
    $arrNew = @($arrAll | Where-Object { ($arrNow -contains $_ -and $_ -ne $strGroup) -or ($Collapsed -and $_ -eq $strGroup) })
    $Settings['NavCollapsedGroups'] = [string[]]$arrNew
    $arrNew
}

function Get-DeviceInspectorNavigationLayout {
    # .SYNOPSIS
    # Returns the groups with the state of each view button: shown or hidden.
    #
    # .DESCRIPTION
    # A view is shown when its group is expanded, and always when it is the view on screen. The layout holds Group, Key,
    # Expanded and View (objects with Name and Shown). A name of no group in Collapsed is ignored.
    #
    # .PARAMETER Collapsed
    # The names of the collapsed groups.
    #
    # .PARAMETER ActiveView
    # The name of the view on screen. Home or an empty name is in no group.
    #
    # .EXAMPLE
    # Get-DeviceInspectorNavigationLayout -Collapsed @('Monitoring') -ActiveView 'Logs'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject[]]
    #
    # .NOTES
    # Positional parameters: none.
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$Collapsed,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$ActiveView = ''
    )

    foreach ($objGroup in $script:arrP27NavigationGroup) {
        $boolExpanded = $Collapsed -notcontains $objGroup.Name
        [pscustomobject]@{
            Group    = $objGroup.Name
            Key      = $objGroup.Key
            Expanded = $boolExpanded
            View     = @(foreach ($strView in $objGroup.View) { [pscustomobject]@{ Name = $strView; Shown = ($boolExpanded -or $strView -eq $ActiveView) } })
        }
    }
}
