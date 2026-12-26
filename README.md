# Device Inspector

[![Latest release](https://img.shields.io/github/v/release/jasonulbright/device-inspector?label=release)](https://github.com/jasonulbright/device-inspector/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/jasonulbright/device-inspector/total?label=downloads)](https://github.com/jasonulbright/device-inspector/releases)
[![Platform](https://img.shields.io/badge/platform-Windows-0078D4)](#requirements)
[![License](https://img.shields.io/github/license/jasonulbright/device-inspector)](LICENSE)

View the operating system, client health, discovery data, hardware inventory, installed applications, deployments, updates, collections, baselines, services and processes of one device in one window. The data comes from a Configuration Manager site and from the device itself. Export the result as JSON or as an HTML report. The inspection is read only. Actions, such as the Machine Policy Retrieval & Evaluation Cycle, run only when **Enable Actions** is on, after a confirmation with a dry run, and each one goes to an action log.

![Device Inspector](docs/images/device-panel.png)

## User guide

The user guide is in [docs/index.md](docs/index.md). It has one page for each part of the window, a settings page, the command line, reference pages and troubleshooting. Every image in it is a capture of the running window. The module also holds functions for tasks that have no page in the window: see [Module functions](docs/reference/module-functions.md).

## Features

- One window with Home and 32 views in six groups:
  - **Devices**: Device List, Device, Device Details, Collections, Device Lookup, Report.
  - **Inventory**: Applications, Updates, Client Updates, Baselines, WMI Browser.
  - **Software Distribution**: Deployments, User Applications, Execution History, Maintenance Windows, App-V 4.6.
  - **Monitoring**: Services, Processes, Logs, Status Messages, Event Monitoring.
  - **Client Agent**: Health, Problems, Client Actions, Cache, Maintenance, Endpoint Protection.
  - **Tools**: Remote Access, Scripts, Action Catalog, Tools, Program Update.
- **Alternate Credentials** uses one other account for the SMS Provider and for every device. The password stays in memory only. See [Alternate credentials](docs/core/window.md#use-alternate-credentials).
- The pages for services, processes, baselines, deployments, client actions and client agent settings change the device only behind Enable Actions, after a confirmation that offers a dry run.
- The pages for Endpoint Protection and App-V 4.6 use the same switch, confirmation and dry run for each change.
- The pages for maintenance, device lookup, scripts, the action catalog and tools use the same confirmation and dry run for each change. A change of several devices shows the device count.
- Shows the applications that the device lists in its uninstall registry keys now (64-bit and 32-bit). Each row has a type, MSI or EXE. A right-click uninstalls or repairs an entry from its key, behind Enable Actions.
- Lists the updates that the site requires for the device and the updates pending in the client policy on the device.
- Says why the device is not up to date: one verdict line, then every cause that applies, with the affected articles. The window, the text report, the JSON export and the HTML export show it.
- Lists the collections of the device and the deployments that target them.
- Keeps going when one part fails. A part that fails (a device that is off, a device the site does not know) is listed under Problems. The other parts still run.
- Exports the inspection as JSON or as a self-contained HTML report.
- The inspection is read only. The tool reads the site with ConfigurationManager cmdlets (and `SELECT` queries through `Invoke-CMWmiQuery` where no cmdlet exists) and reads the device with one remote script block. The inspection never changes the site or the device. A test checks the inspection code and the window script for state-changing commands.
- Actions behind a switch. **Enable Actions** is off at each start. Each action asks for a confirmation that shows the device count, offers a dry run, and writes to the action log with an action ID. An action on a device runs in the background, so you can work on other devices; a device runs one action at a time. See [docs/core/actions.md](docs/core/actions.md).
- Dark and light themes with a runtime toggle, like the other tools of the AppPackager Suite.

## Requirements

- Windows 10 / 11 or Server 2016+
- PowerShell 5.1 (PowerShell 7 also works)
- .NET Framework 4.7.2+
- The Configuration Manager console on the computer that runs the tool. The tool reads the site with the ConfigurationManager PowerShell module, which comes only with the console. Without the console the tool shows a message and stops.
- Network access to the SMS Provider computer.
- WinRM access to the device. The account needs local administrator rights on the device, because the tool reads the device remotely.
- For the site: a domain admin account that is also a local administrator of the SMS Provider computer. It needs no Configuration Manager security role (a new site has no roles). An account with fewer rights on the site is not tested. Do not rely on one.

The window connects with the Windows account that runs it, or with the account that you enter with **Alternate Credentials**. It stores no password. The command-line script accepts `-Credential`.

## Quick Start

1. Download the release zip and extract it to a working folder.
2. Right-click `start-deviceinspector.ps1` and select **Run with PowerShell**, or from a PowerShell prompt:

   ```powershell
   powershell -ExecutionPolicy Bypass -File start-deviceinspector.ps1
   ```
3. Enter the device name. The SMS Provider box shows the saved SMS Provider computer and is read-only. **Options** is the only place that sets the SMS Provider (its FQDN) and the site code. The site code is required when an SMS Provider is set. The footer shows both at the right end, for example `Site XYZ`, a middle dot, and `sms01.example.com`. Select the footer text to open **Options**.
4. Select **Inspect**.

Clear the SMS Provider in **Options** to read only the device. Select **Site Only** to read only the site. Inside the AppPackager Suite, the launcher hands its site code and provider to the tool.

## Panels

Buttons, headers, menu items, check boxes, field labels, check names, group and row names, and window titles are in Title Case. Body text, messages and tooltips are in sentence case.

- **Device** -- a summary line, then a table of properties: operating system, client health (service state, client version, assigned site code, management point, last Hardware Inventory Cycle and last Discovery Data Collection Cycle) and the discovery data and hardware inventory of the site (resource ID, client installed, client version, active, operating system, last logon user, last hardware inventory time).
- **Applications** -- the uninstall registry keys of the device, one row for each key. A filter box and a type list (All, MSI, EXE) limit the rows.
- **Updates** -- the update verdict, the updates that the site lists as required for the device (expired updates are left out; superseded updates are marked) and updates pending on the device with their evaluation state and deadline.
- **Collections** -- the collection memberships, and the deployments that target those collections.
- **Logs** -- the client logs of the device, read over WinRM, with the text of each error code.
- **Cache** -- the content in the client cache of the device, with a delete of one item behind **Enable Actions**.
- **Problems** -- the parts that failed.
- **Device Details** -- hardware, client events, client agent settings, power settings, collection variables and discovery data, one part at a time, with a change of some client agent settings behind **Enable Actions**. **Group Policy Result...** saves the Group Policy report of the device as HTML.
- **Deployments** -- application, package and task sequence deployments of the client and the installed software details, with install, uninstall, repair, cancel, run again, evaluation and policy changes behind **Enable Actions**.
- **Baselines** -- compliance baselines and their configuration items, with an evaluation behind **Enable Actions**.
- **Services** -- the Windows services of the device, with start, stop, restart and startup type behind **Enable Actions**.
- **Processes** -- the processes with their owner, with stop and start behind **Enable Actions**.
- **Health** -- the client health report, client checks and client components. It repairs nothing.
- **Client Actions** -- the client actions behind **Enable Actions** and the action history of the device.
- **User Applications** -- the applications of the signed-in user, with install, uninstall, repair, cancel, approve and deny behind **Enable Actions**.
- **Execution History** -- the history of package and task sequence runs, with delete and restore behind **Enable Actions**.
- **Client Updates** -- the updates on the device and their status, with install behind **Enable Actions**.
- **Maintenance Windows** -- the maintenance windows of the client and their calendar, with create, delete and restore of local windows behind **Enable Actions**.
- **Remote Access** -- the WinRM and Remote Control state, with turn-on of WinRM, restore, Remote Control and a PowerShell console behind **Enable Actions**.
- **Status Messages** -- the status messages of the device on the site, with the text of a message.
- **WMI Browser** -- the namespaces, classes, instances and named queries of WMI on the device.
- **Maintenance** -- client maintenance actions, client and WMI repairs, client installation and removal, and DCOM permissions.
- **Device Lookup** -- find a device on the site, list collections and members, add or remove devices, mark a device for reimage and remove its record.
- **Scripts** -- the script library, an editor with saved scripts, and a run on one device or on several devices. A script that needs a value gets it only where the page knows it: **Reinstall the client** takes the Client Reinstall values of **Options** (or the management point and site code that you typed in the Setup part of **Maintenance**; a run on a list of devices never uses the values read from the inspected device, and its confirmation shows the values and the device count). A script with another mandatory parameter is marked as not runnable from the page, and its tooltip says why.
- **Action Catalog** -- the built-in actions and the actions of trusted action packs, with their parameters.
- **Tools** -- remote and admin tools, three Intel AMT tools and the folders of the device.
- **Report** -- the workstation report, with an export and a copy.
- **Event Monitoring** -- the client events of the device while you watch.
- **Device List** -- the devices of the site by name or by collection.
- **Endpoint Protection** -- the Microsoft Defender Antivirus state of the device, with a quick or full scan and real-time protection on or off behind **Enable Actions**.
- **App-V 4.6** -- the App-V 4.6 applications and packages of the device, with load, unload, repair and delete behind **Enable Actions**.
- **Program Update** -- a check for a newer version of Device Inspector, and the install of a newer suite release.

![Applications](docs/images/apps-panel.png)

![Updates](docs/images/updates-panel.png)

![Collections](docs/images/collections-server.png)

![Problems](docs/images/problems-unreachable.png)

The right-click menus of the Applications, Updates and Collections grids hold the actions. They are off until you turn on **Enable Actions**. See [docs/core/actions.md](docs/core/actions.md).

## Command line

`start-deviceinspector.ps1 [device]` or `-ComputerName <device>` connects to the device at start. `/RegisterConsole` adds Device Inspector to the device menus of the Configuration Manager console (run as administrator), and `/UnRegisterConsole` removes it. `-debug` connects to `127.0.0.1`. `--no-elevate` is accepted and has no effect. `/?` or `-h` shows the list. See [Start arguments](docs/core/window.md#start-arguments).

The window wraps the same module as the script `Invoke-DeviceInspector.ps1`. The script prints the text report and writes JSON with `-JsonPath`:

```powershell
.\Invoke-DeviceInspector.ps1 -ComputerName WS01 -SiteServer sms01.example.com -SiteCode XYZ -JsonPath .\ws01.json
```

| Parameter | Meaning |
|---|---|
| `-ComputerName` | The device. Required. |
| `-SiteServer` | The SMS Provider computer. Omit it to skip the site data. |
| `-SiteCode` | The site code. Required with `-SiteServer`. |
| `-Credential` | Optional credential for both connections. |
| `-SkipDevice` | Do not contact the device. |
| `-JsonPath` | Write the data as JSON (UTF-8 without BOM, dates in ISO 8601 UTC; a deployment deadline has no zone, because the site stores local time). |
| `-MaximumListedItems` | The most entries in each report list. Default 25. The JSON has all entries. |

## Files written on disk

| File | Purpose |
|------|---------|
| `DeviceInspector.prefs.json` | Theme, Site Only and the other settings. With no site chosen, also the site code, the SMS Provider and the last device name |
| `DeviceInspector.windowstate.json` | Window size, position and last-used panel |
| `Logs\DeviceInspector-*.log` | Per-session tool log |
| `Logs\DeviceInspector-startup-*.txt`, `Logs\DeviceInspector-crash-*.txt` | Start transcript; details of an unhandled error |
| `Reports\*` | Exports, with no site chosen |

The AppPackager Suite launcher chooses the site. The tool keeps the site data per site in `%LOCALAPPDATA%\AppPackagerData\sites\<SITE>\tools\device-inspector`: `prefs.json` (site code, SMS Provider, last device), `DeviceInspector-actions.log` and `reports\`. The first start after an update copies the old data there and keeps the old files. See [docs/core/options.md](docs/core/options.md#sites).

## Tests

```powershell
.\Invoke-Checks.ps1
```

The script runs PSScriptAnalyzer with the shared settings, then the Pester tests. The tests need no lab. CI runs the tests under Windows PowerShell 5.1 and PowerShell 7. The window tests (`Tests/Window.Tests.ps1` and the other `*.Window.Tests.ps1` files) open windows off screen and run only when SUITE_ALLOW_WINDOW_TESTS is 1. CI sets it.

## Project Structure

```
device-inspector/
+- start-deviceinspector.ps1         # WPF shell
+- DeviceInspector.Shell.ps1         # Connection row, alternate credentials, Options and setup
+- DeviceInspector.Pages.ps1         # Pages for services, health, client actions, processes, baselines, details, deployments
+- DeviceInspector.ToolPages.ps1     # Pages for remote access, user applications, history, client updates, maintenance windows, messages, WMI
+- DeviceInspector.AdminPages.ps1    # Pages for maintenance, lookup, scripts, catalog, tools, report, events, Endpoint Protection, App-V, update
+- MainWindow.xaml                   # Main window layout
+- Invoke-DeviceInspector.ps1        # Command line entry point
+- Invoke-Checks.ps1                 # Linter and tests
+- Lib/                              # Vendored MahApps.Metro 2.4.10
|  \- SuiteCommon/                   # Vendored shared core: logging, settings, theme, dialogs
+- Module/
|  +- DeviceInspectorCommon.psd1     # Module manifest
|  +- DeviceInspectorCommon.psm1     # Inspection logic and window support
|  \- DeviceInspector*.ps1           # Actions and the functions of each area
+- PackTools/                        # Write, check and install an action pack
+- Scripts/                          # Scripts that come with the tool
+- Tests/                            # Pester 5 tests
+- tools/guide-capture/              # Capture scripts for the guide images (see docs/index.md)
+- docs/reference/read-only-design.md          # Scope, read-only design, limits
```

## License

MIT. See [LICENSE](LICENSE). Third-party notices: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
