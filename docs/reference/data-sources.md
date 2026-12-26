# Data sources and the lab comparison

This page lists the source of each property and the result of the lab comparison of the old and the new read.

## What it does

The page says which cmdlet or which device read gives each property.

## When to use it

Use this page when a value differs from the console, or to find the source of a property.

## Requirements

None.

## Rule

- Data that comes from the device itself stays live. The tool reads it on the device over WinRM (CIM and the registry on the device).
- Data that the site holds (hardware inventory and discovery data) comes from the ConfigurationManager module. The device record comes from `Get-CMDevice`. Other reads use `Invoke-CMWmiQuery` (a ConfigurationManager cmdlet that runs a WQL `SELECT` on the open site drive): a read that no cmdlet returns, and a read for which the cmdlet returns more objects than the device needs.
- The tool needs the Configuration Manager console on the computer that runs it. The ConfigurationManager module comes only with the console. The site code is required when an SMS Provider is set.
- The cmdlets work only from a site drive. The tool opens a `CMSite` drive for the site code, checks the site with `Get-CMSite`, reads, and then removes the drive that it created.

## Site data

Compared on 2026-11-06 on the lab site for the workstation and the server. "Old" is the CIM read of version 2026.11.06.0001 (`root\sms\site_<site code>`, `Get-CimInstance`). "New" is the cmdlet read. The column "New source" shows the source that the tool uses now. For collection names, deployments and required updates, a later version replaced the cmdlet of the comparison with a query. The results in those three rows are those of the cmdlet read.

| Field | New source | Old CIM class | Result | Notes |
|---|---|---|---|---|
| Device found, resource ID | `Get-CMDevice -Name <name> -Fast -DisableWildcardHandling` | `SMS_R_System` | Match | The name has no domain suffix. One call gives all the record fields below. |
| Client installed | `Get-CMDevice` `IsClient` | `SMS_R_System.Client` | Match | |
| Client version | `Get-CMDevice` `ClientVersion` | `SMS_R_System.ClientVersion` | Match | The device reports the same version live. |
| Active | `Get-CMDevice` `IsActive` | `SMS_R_System.Active` | Match | |
| Operating system | `Get-CMDevice` `DeviceOS` | `SMS_R_System.OperatingSystemNameandVersion` | Match | The site text is generic ("Microsoft Windows NT Workstation 10.0"). The device block reads the real caption live. |
| Last logon user | `Get-CMDevice` `LastLogonUser` | `SMS_R_System.LastLogonUserName` | Match | |
| Last Hardware Inventory | `Invoke-CMWmiQuery` on `SMS_G_System_WORKSTATION_STATUS` (`LastHardwareScan`), as the local clock time of the device. Fallback with no row: `Get-CMDevice` `LastHardwareScan`. | `SMS_G_System_WORKSTATION_STATUS.LastHardwareScan` | **Differs** | See below. |
| Installed applications | `Invoke-CMWmiQuery` on `SMS_G_System_ADD_REMOVE_PROGRAMS` and `_64` | same classes | Match (18 rows on the workstation, 74 on the server) | No cmdlet returns the hardware inventory classes of one device. |
| Collection memberships (IDs) | `Invoke-CMWmiQuery` on `SMS_FullCollectionMembership` | same class | Match (11 on the workstation, 5 on the server) | A cmdlet route exists: `Get-CMCollectionMember -ResourceId` for each device collection. It returned the same sets. It made one call for each of the 26 device collections and took about 4 s, against about 0.3 s for the one query. The tool keeps the query. |
| Collection names | `Invoke-CMWmiQuery` on `SMS_Collection`, for the collection IDs of the device (the lab compared `Get-CMDeviceCollection`) | `SMS_Collection` | Match | |
| Deployments of those collections | `Invoke-CMWmiQuery` on `SMS_DeploymentSummary`, for the collection IDs of the device (the lab compared `Get-CMDeployment`) | `SMS_DeploymentSummary` | Rows match (13 on the workstation, 1 on the server). **Deadline text differs.** | See below. |
| Required updates | `Invoke-CMWmiQuery` on `SMS_UpdateComplianceStatus` (all rows of the device, then status 2), details from `SMS_SoftwareUpdate`, 100 update IDs for each query (the lab compared `Get-CMSoftwareUpdate`) | `SMS_UpdateComplianceStatus`, `SMS_SoftwareUpdate` | Match (7 on the workstation, 4 on the server) | No cmdlet returns the update status of one device. Expired updates are left out. |

### Last hardware inventory differs

The table is dated 2026-11-06.

| Device | Device, live (inventory cycle start) | Cmdlet: `Get-CMDevice` | Class: `SMS_G_System_WORKSTATION_STATUS` (CIM read) |
|---|---|---|---|
| Workstation | 2026-11-05T17:40:51Z | 2026-11-05T17:41:51Z | 2026-11-05T13:41:51Z |
| Server | 2026-11-02T12:11:51Z | 2026-11-02T12:12:40Z | 2026-11-02T08:12:40Z |

On 2026-11-06 the cmdlet value fit the device and the class value read through CIM was 4 hours early. Both values come with no zone. The CIM read gave the wrong time.

On 2026-11-10 the `Get-CMDevice` value of the workstation kept the date of an older report (2026-11-05) for hours after the site loaded a new full report. The class value, read with `Invoke-CMWmiQuery`, held the new scan time as the local clock time of the device. Microsoft Learn does not document why the `Get-CMDevice` value lags. The cause is not known.

The tool now shows the class value as the **Last Hardware Inventory** property, with the label "(device local time)". It does not convert the value. If the class has no row for the device, the tool shows the `Get-CMDevice` value in UTC and says that it can lag. The inventory check uses the same read.

### Deployment deadline differs in text

The site stores the deadline of a deployment as the local time that the administrator entered, with no zone. A test deployment on the lab confirmed it: a deadline entered as 2026-12-04 17:00 came back as 17:00 from `Get-CMDeployment`, from `Get-CMSoftwareUpdateDeployment` and from the CIM class. Version 2026.11.06.0001 added a "Z" to this value, which is wrong. The tool now writes the deadline without a zone: `2026-12-04T17:00:00`.

## Device data (live)

These stay on the device. `Invoke-Command` runs one script block on the device over WinRM. The block reads the data below, and it is not cached.

| Property | Source on the device |
|---|---|
| Operating system caption, version, build, architecture, last boot | `Win32_OperatingSystem` |
| Client service state and start mode | `Win32_Service` (`CcmExec`) |
| Client version, assigned site code, management point | `root\ccm` `SMS_Client`, `CCM_Authority` |
| Last hardware and discovery inventory cycle | `root\ccm\invagt` `InventoryActionStatus` |
| Installed applications (the Applications panel) | The machine-wide uninstall registry keys (`HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall` and the `WOW6432Node` key). One entry for each key, with the view (`64-bit` or `32-bit`), the key name, `DisplayName`, `DisplayVersion`, `Publisher`, `InstallDate`, `UninstallString`, `QuietUninstallString`, `SystemComponent` and `WindowsInstaller`. An entry with no display name is left out. Entries with `SystemComponent` set to 1 are kept, and their actions are off. The panel does not compare them with the site inventory. The inventory check uses the names, the versions and the install dates. |
| Client application policy (the text report and the JSON export only) | `root\ccm\ClientSDK` `CCM_Application` |
| Pending updates in the client policy (with `UpdateID` and `ComplianceState` for the install action, and `ErrorCode`) | `root\ccm\ClientSDK` `CCM_SoftwareUpdate` |
| Software updates on or off in the client settings | `root\ccm\Policy\Machine\ActualConfig` `CCM_SoftwareUpdatesClientConfig` |
| Last software update scan | `root\ccm\ScanAgent` `CCM_ScanUpdateSourceHistory` |
| Maintenance windows | `root\ccm\ClientSDK` `CCM_ServiceWindow` |
| Restart pending | `root\ccm\ClientSDK` `CCM_ClientUtilities`, method `DetermineIfRebootPending` (a read) |

## Site against device

| Property | Workstation | Server | Which source is right |
|---|---|---|---|
| Client version | site and device equal | site and device equal | Equal. |
| Operating system | site: generic text. Device: Windows 11 Enterprise Evaluation 10.0.26200 | site: generic text. Device: Windows Server 2025 Datacenter Evaluation 10.0.26100 | The device. The site stores the generic product line. |
| Installed applications | site inventory 18 rows, device 9 rows | site 74, device 25 | They measure different things. The site lists the 32-bit and 64-bit Add Remove Programs inventory. The device lists the machine-wide uninstall keys. The Applications panel shows the device list only. The inventory check compares the two lists by name. |
| Required updates | site 7 | site 4 | The site value comes from the last update scan that the client reported. The device list holds only the updates in the client policy (1 on the workstation, 0 on the server). The device is right for now. The site is right for what the client last reported. The panel shows both. |

## Time

Both devices, site data only, from the workstation to the server: 1.6 s with CIM (version 0001) and 6.5 s with the cmdlets (measured on 2026-11-06, including the first load of the module). These times are of the cmdlet read. The tool now names the collection IDs and the update IDs of the device in its queries, so the site returns only those objects.

## Links

- [Get-CMDevice](https://learn.microsoft.com/powershell/module/configurationmanager/get-cmdevice): Describes the cmdlet that gets the device object of the site.
