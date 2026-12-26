# Read-only design

This page lists what Device Inspector reads, how the inspection stays read only, how the actions are kept apart, and the limits.

## What it does

The page states the scope and the design rules of the tool.

## When to use it

Use this page to check what the tool touches before you run it on a device.

## Requirements

None.

## What the tool reads

| Source | Command | Data |
|---|---|---|
| Site | `Get-CMSite` | No data. The tool runs it once, when it opens the site drive, to check that the site answers. |
| Site | `Get-CMDevice -Name <name> -Fast -DisableWildcardHandling` | Device object (resource ID, client installed, client version, active, operating system, last logon user). Its last hardware inventory time is the fallback for the Last hardware inventory property. |
| Site | `Invoke-CMWmiQuery` on `SMS_CM_RES_COLL_<collection ID>` | The Device List panel: the devices that match a name pattern or a collection. |
| Site | `Invoke-CMWmiQuery` on `SMS_G_System_WORKSTATION_STATUS` | The last hardware inventory time, as the local clock time of the client. One read serves the Last hardware inventory property and the inventory check. |
| Site | `Invoke-CMWmiQuery` on `SMS_G_System_ADD_REMOVE_PROGRAMS` and `SMS_G_System_ADD_REMOVE_PROGRAMS_64` | Installed applications from hardware inventory (32-bit and 64-bit). |
| Site | `Invoke-CMWmiQuery` on `SMS_FullCollectionMembership` | Collection memberships (collection IDs, and `IsDirect` for the membership rule). |
| Site | `Invoke-CMWmiQuery` on `SMS_Collection` | The names of the collections of the device. One query names them by ID. |
| Site | `Invoke-CMWmiQuery` on `SMS_DeploymentSummary` | Deployments targeted at those collections. One query names the collections. |
| Site | `Invoke-CMWmiQuery` on `SMS_UpdateComplianceStatus` (all rows of the device, then status 2), then on `SMS_SoftwareUpdate` (100 update IDs for each query) | Updates that the site lists as required for the device. Expired updates are left out. |
| The device | `Invoke-Command` with one script block | Operating system (caption, version, build, architecture, last boot). Client health (`CcmExec` service state and start mode, client version, assigned site code, current management point, last Hardware Inventory Cycle, last Discovery Data Collection Cycle). Installed applications from the uninstall registry keys (one entry for each key, with the view, the key name and the uninstall strings). Client application policy (`CCM_Application`, for the text report and the JSON export only). Pending updates in the client policy (`CCM_SoftwareUpdate`). For the update verdict: the software update client setting (`CCM_SoftwareUpdatesClientConfig`), the last scan (`CCM_ScanUpdateSourceHistory`), the maintenance windows (`CCM_ServiceWindow`) and the restart state (`CCM_ClientUtilities.DetermineIfRebootPending`). |
| The device | `Invoke-Command` with one script block (Logs panel) | The log folder of the client (`LogDirectory` of `HKLM\SOFTWARE\Microsoft\CCM\Logging\@Global`, or `CCM\Logs` in the Windows folder), the names, sizes and times of its `.log` and `.lo_` files, and the last lines of one log (`Get-Content -Tail`). The log name goes to the device as an argument and is checked on both sides: one file name, no folder. |
| The device | `Invoke-Command` with one script block (Cache panel) | `CacheConfig` (location and size) and `CacheInfoEx` (content ID, version, size, reference count, persist setting, last reference, folder) of `root\ccm\SoftMgmtAgent`. |

`Invoke-CMWmiQuery` is a ConfigurationManager cmdlet. The tool uses it where no cmdlet returns the data of one device: the installed applications of hardware inventory, the collection memberships, the required updates and the last hardware inventory time. It also uses it where the cmdlet reads more objects than the device needs: the device list, the collection names, the deployments and the update details. See [Data sources](data-sources.md).

Two "last hardware inventory" values exist on purpose. The site value is the last hardware inventory time that the site stored. The device value is the start time of the last Hardware Inventory Cycle on the client. They can differ.

### What the pages read

**Services**, **Processes**, **Health**, **Baselines**, **Device Details**, **Deployments**, **Endpoint Protection** and **App-V 4.6** read the device over WinRM when you select their list or read button. They change nothing. Each page names its content: see [Documentation](../index.md). After an inspection that read the site, **Collection Variables** also calls `Get-CMDevice`, a `SELECT` on `SMS_FullCollectionMembership` and `Get-CMDeviceCollectionVariable`.

## Read-only design

- The site is read with `Get-CMSite`, `Get-CMDevice` and `Invoke-CMWmiQuery`, as in the table. Every `Invoke-CMWmiQuery` call goes through the private function `Invoke-SiteQuery`, which refuses every query that does not start with `SELECT`. No command of the site read creates, changes or removes an object on the site.
- To use the cmdlets, the tool creates a `CMSite` drive in its own PowerShell session and sets the location to it. After the read, it sets the location back and removes the drive that it created. The drive exists only in the session on this computer.
- The device is read with `Invoke-Command` and one fixed script block. The block calls `Get-CimInstance` and `Get-ItemProperty` and no write command. It calls one client method, `CCM_ClientUtilities.DetermineIfRebootPending`, which returns the restart state and changes nothing. A test allows this one `Invoke-CimMethod` call in the inspection code and no other.
- A Pester test parses the module with the PowerShell parser and fails if the module calls a command from a list of state-changing commands. The read-only panels live in `Module/DeviceInspectorPanels.ps1`, and a test of their own parses that file and the text that it sends to the device against the same list, with `Invoke-CimMethod` added. A second test does the same for the window script, and also fails if the window script calls `Invoke-Command`. A third test checks that the site query function refuses a `DELETE` and an `UPDATE` query.
- The computer name is validated by pattern. The site read uses the name without a domain suffix. Collection IDs from the site are checked against `^[A-Za-z0-9]{8}$` before they are used.
- The only files the tool writes are its log files, its settings files and the exports that the person names. In an installation of the suite, the shared update check also writes `%LOCALAPPDATA%\AppPackagerSuite\update-check.json`.
- The tool uses the permissions of the Windows account that runs it, or of the [alternate credentials](../core/window.md#use-alternate-credentials). It holds that password in memory only and stores no password.

## Actions

In the window, only the actions change the device or the site. The actions of the panels live in `Module/DeviceInspectorActions.ps1`. The actions of the pages live in the `Module/DeviceInspector.P*.ps1` files. Both are apart from the inspection code in `Module/DeviceInspectorCommon.psm1`, so that the read-only test of the inspection code still parses one file. The rules:

- The **Enable Actions** switch is off at each start and is not saved. The window checks it before it shows the confirmation.
- Each action asks for a confirmation that names the action and shows the number of devices and their names.
- Each action has a dry run. The dry run runs the same code on the device, reads the state, lists the steps and skips every call that changes state. A test runs each device script with the dry run and fails if it calls a method.
- Each run and each dry run goes to the action log with an action ID. See [Actions](../core/actions.md).
- An action on a device runs in its own background task, and a device runs one action at a time. This code stays in the actions file and in the window script. The window script calls no command that changes the device or the site.
- In `Module/DeviceInspectorActions.ps1`, the calls that change state (`Invoke-CimMethod`, `Start-Process`) appear only in the device scripts. `Start-Process` appears only in the application action script block, which runs the installer. A test checks this.
- The module also holds functions that change a device or the site and have no page in the window. A call from PowerShell has no **Enable Actions** switch and no confirmation. See [Module functions](module-functions.md).

The right-click menus of the Applications, Updates and Collections grids hold the action entries: the Updates menu installs pending updates, the Applications menu uninstalls and repairs applications, and the Collections menu removes and adds a direct membership rule (see [Actions](../core/actions.md)). The collection browser reads the device collections with one `SELECT` query on `SMS_Collection`.

The site actions use the ConfigurationManager cmdlets with the site drive, as the site read does. The cmdlets that change the site (`Add-CMDeviceCollectionDirectMembershipRule`, `Remove-CMDeviceCollectionDirectMembershipRule`, `Invoke-CMCollectionUpdate`, `Invoke-CMClientAction`) appear only in the collection change function. A test checks this.

## Known limits

- The tool needs the Configuration Manager console on the computer that runs it.
- The site value of the last hardware inventory comes from `SMS_G_System_WORKSTATION_STATUS`, as the local clock time of the device with no zone conversion. Version 2026.11.06.0001 read the same class through CIM and showed it 4 hours early. The tool now reads it with `Invoke-CMWmiQuery` and does not convert it. With no row in the class, the tool shows the `Get-CMDevice` value and says that it can lag.
- A deployment deadline is shown as the local time that the site stores, with no zone.
- The tool shows deployments that target a collection of the device. It does not show the per-device result of each deployment.
- The site inventory list depends on the hardware inventory classes `Add Remove Programs` and `Add Remove Programs (64)`. The classes must be enabled in the client settings.
- The device list reads the machine-wide uninstall keys only. Per-user installs are not listed. System components are listed, and their actions are off.
- The Applications panel is a live view of the uninstall keys. It does not compare them with the site inventory. Uninstall and Repair run on the device from the uninstall key (see [Actions](../core/actions.md#uninstall-or-repair-an-application)). They are write actions behind **Enable Actions**, not part of the inspection.
- The inventory check compares dates and application names only. An application removed after the last hardware inventory cycle makes the state **Corrupt** until the next cycle.
- A device name that has several resource records in the site uses the first record and adds a problem line.
- The updates that the site lists as required come from the update compliance status of the site. They can lag the state on the device.

## Links

- [Get-CimInstance](https://learn.microsoft.com/powershell/module/cimcmdlets/get-ciminstance): Describes the read command that the tool uses on the device.
