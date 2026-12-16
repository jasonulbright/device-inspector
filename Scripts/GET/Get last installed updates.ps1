<#
.SYNOPSIS
    Shows the newest entries of the Windows Update history.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [ValidateRange(1, 500)]
    [int]$Count = 20
)

$ErrorActionPreference = 'Stop'
$searcher = (New-Object -ComObject 'Microsoft.Update.Session').CreateUpdateSearcher()
$total = $searcher.GetTotalHistoryCount()
"History entries: $total."
if ($total -gt 0) {
    foreach ($entry in @($searcher.QueryHistory(0, [math]::Min($total, $Count)))) {
        '{0:yyyy-MM-dd HH:mm} result {1} {2}' -f $entry.Date, $entry.ResultCode, $entry.Title
    }
}
