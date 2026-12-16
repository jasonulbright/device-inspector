# Module functions

The module `Module\DeviceInspectorCommon.psd1` holds more functions than the window shows. This page lists the functions for tasks that have no page or control in the window. Call them from PowerShell.

## What it does

The tables name each area, its functions and what they do. `Get-Help <function> -Full` shows the parameters.

## When to use it

Use it for a task that the window does not offer, or to script a task for one device.

## Requirements

- The requirements of the tool. See [Getting started](../getting-started.md).
- The rights in [Permissions](permissions.md). Most functions connect to the device over WinRM, or to the site with the ConfigurationManager cmdlets.

## Steps

1. Open PowerShell in the folder of the tool.
2. Import the module:

   ```powershell
   Import-Module .\Module\DeviceInspectorCommon.psd1
   ```

3. Call a function, for example:

   ```powershell
   Get-DeviceInspectorServiceWindow -ComputerName WS01
   ```

A call from PowerShell has no **Enable Actions** switch and no confirmation dialog. Many functions that change something have a `-DryRun` parameter. Use it first.

## Functions

### WinRM, users and Remote Control

| Functions | What they do |
|---|---|
| `Test-DeviceInspectorWinRm`, `Get-DeviceInspectorWinRmState`, `Enable-DeviceInspectorWinRm`, `Restore-DeviceInspectorWinRm` | Test WinRM, turn it on over DCOM on a device that has none, and put the earlier state back. A run needs `-ExpectedDeviceId` with the `DeviceId` of a dry run. A restore ends all remote PowerShell sessions on the device. |
| `Get-DeviceInspectorSignedInUser`, `Get-DeviceInspectorUserApplication`, `Invoke-DeviceInspectorUserApplicationAction`, `Invoke-DeviceInspectorUserApplicationRequest` | List the applications of a signed-in user, install, uninstall, repair or cancel them as that user, and send or take back an application request on the site. |
| `Get-DeviceInspectorRemoteViewer`, `Get-DeviceInspectorRemoteControlStatus`, `Start-DeviceInspectorRemoteControl`, `Get-DeviceInspectorRemoteControlLastLaunch` | Find the Configuration Manager Remote Control viewer of the console, read the remote control client settings and start the viewer. The client settings decide the permission prompt. |

### History, policy results and queries

| Functions | What they do |
|---|---|
| `Get-DeviceInspectorExecutionHistory`, `Remove-DeviceInspectorExecutionHistory`, `Restore-DeviceInspectorExecutionHistory` and related functions | List the execution history of programs and task sequences, delete entries after a copy, and put them back. Without its history entry, the client can run a program again. |
| `Get-DeviceInspectorGpResult` | Gives the Group Policy result of the device as an HTML report. |
| `Get-DeviceInspectorResourceRecord` | Gives the resource record that the site holds for a device. |
| `Get-DeviceInspectorStatusMessage`, `Get-DeviceInspectorStatusMessageDetail` | List the status messages of one device from the site, with their text and attributes. |
| `Get-DeviceInspectorWmiNamespace`, `Get-DeviceInspectorWmiClass`, `Get-DeviceInspectorWmiInstance`, `Get-DeviceInspectorWmiInstanceDetail`, `Get-DeviceInspectorAdhocQuery`, `Invoke-DeviceInspectorAdhocQuery` | Browse WMI of a device and run named queries. They read only. A class of the Windows Installer provider, such as `Win32_Product`, is not read, because a read of it can repair installed products. |

### Software updates and maintenance windows

| Functions | What they do |
|---|---|
| `Get-DeviceInspectorSoftwareUpdate`, `Install-DeviceInspectorSoftwareUpdate`, `Wait-DeviceInspectorSoftwareUpdate`, `Get-DeviceInspectorUpdateStatus` and related functions | List the software updates that a device needs, install the selected, required or mandatory updates, follow their state and read the scan status. An install has no undo. |
| `Open-DeviceInspectorRemoteConsole` | Opens a local Windows PowerShell window with a remote session to the device. |
| `Get-DeviceInspectorServiceWindow`, `Get-DeviceInspectorServiceWindowCalendar`, `New-DeviceInspectorServiceWindow`, `Remove-DeviceInspectorServiceWindow`, `Restore-DeviceInspectorServiceWindow` | List maintenance windows, create and delete local windows, and put a deleted window back. The tool refuses to delete a window of the site. |

### Client maintenance and collections

| Functions | What they do |
|---|---|
| `Get-DeviceInspectorMaintenanceAction`, `Invoke-DeviceInspectorMaintenanceAction` | Run client schedules, reset single client states, disconnect or sign out users and shut the device down. |
| `Get-DeviceInspectorWmiRepositoryState`, `Invoke-DeviceInspectorRepair`, `Get-DeviceInspectorDcomPermission`, `Invoke-DeviceInspectorDcomPermissionReset` | Verify the WMI repository, repair the WMI repository, client namespace, message queue or client certificate, and reset one DCOM permission to the Windows default. |
| `Invoke-DeviceInspectorClientInstall`, `Invoke-DeviceInspectorClientUninstall`, `Invoke-DeviceInspectorClientInstallScript` and related functions | Install, reinstall or remove the Configuration Manager client, or run an edited install script. |
| `Get-DeviceInspectorCollectionCatalog`, `Get-DeviceInspectorCollectionMemberList`, `Invoke-DeviceInspectorCollectionBatch` | List collections and members, and add or remove the direct membership rules of a list of devices. |
| `Find-DeviceInspectorDevice`, `Set-DeviceInspectorReimageMark`, `Remove-DeviceInspectorSiteDevice` | Find a device by name, serial number or MAC address, add it to a reimage collection, or delete its device record from the site. |

A state reset, a session action, a repair, a client installation and a client uninstall are refused during a task sequence, client setup or installation.

### Scripts, catalog and action packs

| Functions | What they do |
|---|---|
| `Get-DeviceInspectorScriptLibrary`, `Invoke-DeviceInspectorScript`, `Save-DeviceInspectorSavedScript` and related functions | Keep saved scripts and script libraries, and run a script on one or several devices. The signing settings decide which script can run. A script with the Disruptive mark needs `-ConfirmDisruptive`. A set of scripts comes with the tool in the `Scripts` folder. |
| `Get-DeviceInspectorActionCatalog`, `Invoke-DeviceInspectorCatalogAction`, `Install-DeviceInspectorPack`, `Test-DeviceInspectorPack` and related functions | List and run the actions of the catalog. An action pack runs only when the machine policy in `HKLM\SOFTWARE\Policies\DeviceInspector` trusts it. |

The scripts in `PackTools` write (`New-DeviceInspectorPackContent.ps1`), check (`Test-DeviceInspectorPackContent.ps1`) and install (`Install-DeviceInspectorPackContent.ps1`) an action pack.

### Admin tools, reports and events

| Functions | What they do |
|---|---|
| `Get-DeviceInspectorTool`, `Start-DeviceInspectorTool`, `Get-DeviceInspectorFolder`, `Open-DeviceInspectorFolder` | Start an admin tool of this computer for a device, and open its folders in File Explorer. |
| `Get-DeviceInspectorWorkstationReport`, `Export-DeviceInspectorWorkstationReport`, `Copy-DeviceInspectorWorkstationReport` and related functions | Read a workstation report of one device and write it as HTML or text. |
| `Start-DeviceInspectorClientEventWatch`, `Receive-DeviceInspectorClientEvent`, `Stop-DeviceInspectorClientEventWatch`, `Get-DeviceInspectorPolicyBody` | Watch the client events of a device, and download the policy of a download event from the management point. A policy can hold sensitive values. |

### Defender, software catalog and update of the tool

| Functions | What they do |
|---|---|
| `Get-DeviceInspectorDefenderStatus`, `Start-DeviceInspectorDefenderScan`, `Set-DeviceInspectorDefenderRealTimeProtection` | Read the Microsoft Defender Antivirus state, start a scan, and turn real-time protection on or off. Off needs `-AcknowledgeProtectionOff`. |
| `Get-DeviceInspectorRuckZuckCatalog`, `Select-DeviceInspectorRuckZuckPackage`, `Get-DeviceInspectorRuckZuckCategory`, `Open-DeviceInspectorRuckZuckProductPage` | Read the software catalog of ruckzuck.tools and open a product page. |
| `Get-DeviceInspectorUpdateState`, `Install-DeviceInspectorUpdate` | Check for a newer version, and install a newer suite release with its signed installer. |

### Start, settings, connection and console

| Functions | What they do |
|---|---|
| `ConvertTo-DeviceInspectorStartOption`, `Get-DeviceInspectorUsageText`, `Get-DeviceInspectorConnectionWarning`, `Test-DeviceInspectorPing` | Interpret a command line, give the connection warnings and send one ping. |
| `Get-DeviceInspectorSettingDefault`, `Set-DeviceInspectorSetting` and related functions | Check and keep settings such as the script signer trust, recent devices, pinned pages, site, first setup and log retention. |
| `Set-DeviceInspectorConnectionOption`, `Get-DeviceInspectorConnectionProbe`, `Get-DeviceInspectorDossier`, `Connect-DeviceInspectorShare` | Set the WinRM port and SSL, test a device and its client, and open a share session with a given credential. |
| `Get-DeviceInspectorAbout`, `Get-DeviceInspectorPrerequisite`, `Open-DeviceInspectorProjectPage` | Give the About data and the prerequisites, and open the project pages. |
| `Register-DeviceInspectorConsoleExtension`, `Unregister-DeviceInspectorConsoleExtension` | Add the tool to the device menus of the Configuration Manager console, and remove it. The registration writes nothing while the start script has no `ComputerName` parameter. |

## Options and settings of this page

None.

## Limits

- The window has no page for these tasks.

## Troubleshooting

See [Troubleshooting](../troubleshooting.md).

## Links

- [Get-Help](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/get-help): Describes how to view the help of a function.
