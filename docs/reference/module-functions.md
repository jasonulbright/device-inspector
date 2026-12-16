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
   Get-DeviceInspectorWmiRepositoryState -ComputerName WS01
   ```

A call from PowerShell has no **Enable Actions** switch and no confirmation dialog. Many functions that change something have a `-DryRun` parameter. Use it first.

## Functions

### Action pack tools

The scripts in `PackTools` write (`New-DeviceInspectorPackContent.ps1`), check (`Test-DeviceInspectorPackContent.ps1`) and install (`Install-DeviceInspectorPackContent.ps1`) an action pack.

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
