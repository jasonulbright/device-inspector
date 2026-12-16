# Changelog

All notable changes to Device Inspector are documented in this file.

## [Unreleased]

### Added

- Maintenance page: client maintenance actions, client and WMI repairs, client installation, removal and install script, and DCOM permissions.
- Device Lookup page: find a device on the site, list collections and members, add or remove devices with a result for each device, mark a device for reimage and remove its record.
- Scripts page: the script library, an editor with saved scripts, and a run on the inspected device or on several devices.
- Action Catalog page: built-in actions and action packs with their parameters, a pack check and a pack installation.
- Tools page: remote and admin tools and the folders of the device.
- Report page: the workstation report with a choice of sections, an export and a copy.
- Event Monitoring page: the client events of the device while you watch, and the policy of a download event.
- Pages for services, health, client actions, processes, compliance baselines, device details and deployments, with their menus. Each change asks for a confirmation and offers a dry run, behind Enable Actions.
- Services page: list, filter and change the services of the device.
- Health page: the client health report, the client checks and the client components. It repairs nothing.
- Client Actions page: start a client action and see the action history of the device.
- Processes page: list the processes, stop one and start a command line.
- Baselines page: list the compliance baselines, see the configuration items and evaluate.
- Device Details page: hardware, client events, client agent settings, power settings and collection variables.
- Deployments page: application, package and task sequence deployments and the installed software details.
- Logs panel: list the client logs of the inspected device and read the last lines of one log, with the type, the component and the text of each error code. It reads only.
- Cache panel: list the content in the client cache of the inspected device, with the cache location and size.
- Delete from Cache, behind Enable Actions: delete one cache item through the client, never forced. Content that persists in the cache or is in use is not deleted.
- Module functions for Windows services: list them, start, stop, restart and set the start type, with a dry run.
- Module functions for client actions: policy, inventory, software update cycles, policy reset, restarts, gpupdate for the computer and client repair, with a dry run and the action history of a device.
- Module functions for processes: list, stop and start, with a dry run. A critical Windows process is not stopped.
- Module functions for compliance baselines: list, read the report and start an evaluation.
- Module functions for device data: the hardware of the device, client events, power settings, collection variable names, and read and change of client agent settings.
- Module functions for deployments: list the deployed applications and programs, install, uninstall, repair or cancel an application, run a program again and start an application evaluation.
- Module functions for client health: the report of the client health check, the installed components and read-only client checks.
- Module functions for WinRM: test it, turn it on over DCOM on a device that has none, and put the earlier state back.
- Module functions for applications of a user: list them, install or uninstall as the signed-in user, and send or take back an application request.
- Module functions for remote control: find the viewer, read the policy of the device and start the viewer, with a dry run.
- Module functions for the execution history: list the entries, delete entries and put deleted entries back.
- Module function for the group policy result of a device as an HTML report.
- Module function for the resource record that the site holds for a device.
- Module functions for the status messages of a device.
- Module functions for WMI: browse namespaces, classes and instances, and run named queries. A class of the Windows Installer provider, such as Win32_Product, is not read, because a read of it can repair installed products.
- Module functions for software updates: list, install the selected, required or mandatory updates, wait, read the update status and open a remote console.
- Module functions for maintenance windows: list them with a calendar, create and delete a local window and put a deleted window back. A delete that leaves no window, and a restore of a window that is open, give a warning.
- Module functions for client maintenance: run the client schedules, reset single client states, disconnect or sign out users and shut the device down, with a dry run.
- Module functions for repairs: the WMI repository, the client namespace, the message queue, the client certificate and the DCOM permissions, and client install and uninstall.
- Module functions for collections and devices: list collections and members, add or remove a list of devices, find a device, mark it for reimage and delete the device in the site.
- Module functions for scripts: saved scripts, script libraries with the signing rules, and a run on one or several devices. A set of scripts comes with the tool.
- Module functions for the action catalog and action packs that the machine policy trusts, with three tools in PackTools to write, check and install a pack.
- Module functions for admin tools: start a tool for a device and open its folders.
- Module functions for the workstation report: read it and write it as HTML or text.
- Module functions to watch the client events of a device and to read the policy of a download event.
- Module functions for Microsoft Defender Antivirus: state, scan and real-time protection.
- Module functions for the RuckZuck software catalog and for the update check and update of the tool.
- Module functions for the start of the application: the command line with no account argument, the connection warnings, the window title and ping.
- Module functions for the settings: WinRM port and SSL, theme, script signer trust, recent devices, pinned pages, page search, site, first setup and log retention.
- Module functions for the connection: a probe of the device and its client, a dossier with the computer, BIOS, disk, BitLocker and network data, and a share session with a given account.
- Module functions for the About page, the prerequisites and the project pages.
- Module functions that add Device Inspector to the device menus of the Configuration Manager console and remove it.

### Changed

- The agent setting change restarts the SMS Agent Host service with the same code as the service restart.

### Fixed

- The maintenance window times, the update deadlines and the application evaluation times of a device that is not at UTC are now correct, also in the module functions for deployments, software updates and the WMI browser. They showed the local clock time of the device as UTC, so the update verdict could call a future deadline passed, or a closed maintenance window open.
- The text in the Problems view is readable in the dark theme.

## [2026.12.14.0028] - 2026-12-14

## The guide images show the current application

### Changed

- Retake the guide images with the current application.

## [2026.12.12.0027] - 2026-12-12

## Error codes now come with their text

### Added

- Show the text of an error code in the update verdict, in a new ErrorText field of each pending update, and on the exit code lines of msiexec actions.

### Changed

- Update the shared library copy. It can give the text of an error code.

## [2026.12.12.0026] - 2026-12-12

## 1 verdict line says why a device is not up to date

### Added

- Update verdict: the Updates panel says why one device is not up to date. It shows one verdict line, then every cause that applies, with the affected articles. The text report, the JSON export and the HTML export hold the same result.
- Device reads for the verdict: the software update client setting, the last scan time, the maintenance windows, the restart state and the error code of a pending update.

## [2026.12.12.0025] - 2026-12-12

## 12 tooltips reworded in Device Inspector

### Changed

- Reword 12 tooltips so every tool says the same thing in the same words.
- Say "dialog" in dialog button tips, and name ConfigMgr in ID column tips.
- Add tooltips to controls that had none.

## [2026.12.07.0024] - 2026-12-07

## 0 internal references left in the lexicon copy

### Changed

- Remove internal references from the lexicon copy.
- Load the shared library under a portable PowerShell 7.

## [2026.12.07.0023] - 2026-12-07

## Drops 6 more secret names when site data is copied

### Changed

- Drop six more secret names from the shared site file copy.

## [2026.12.05.0022] - 2026-12-05

## 8 changes: the site connection works with a site saved twice

### Changed

- Synchronize the shared SuiteCommon module.

### Fixed

- Connect when the ConfigMgr console saved one site twice.
- Refuse a connection to another site than the one asked for.
- Reconnect when the site drive names another server than the provider.
- Write the shared site file from one process at a time.
- Report a save that could not update the shared site file.
- Retry old site data after a conflict, and keep files already copied.
- Write a warning to the log when settings are not saved completely.

## [2026.12.01.0021] - 2026-12-01

## 13 changes: collection changes kept whole on Cancel, tooltips and fixes

### Added

- Add tooltips to the context menu items before the menu opens.

### Fixed

- Finish a collection change on Cancel and show its result.
- Keep the window open while a collection change runs.
- Keep the window open when a collection change starts while the close warning shows.
- Reject a handoff that is too deep to check.
- Reject a handoff that is an array.
- Read and write one file for a relative handoff path.
- Report an error that a site action writes without stopping, with the finished steps.
- Enter the site drive again when an earlier action left another drive current.
- Drop a dry-run site action at once when Cancel is selected while connecting.
- Dispose an abandoned background pipeline after it stops.
- Stop the queued items of a read-only action at Cancel.
- End the background session thread so the process no longer crashes on exit.

## [2026.11.22.0020] - 2026-11-22

## 1 change: data per site under the data folder

### Changed

- Keep the action log, reports and site settings per site under the data folder.

## [2026.11.20.0019] - 2026-11-20

## 9 changes: two-query collection reads, ConfigMgr wording, tooltips, grid columns sized to text

### Changed

- Write hardware inventory cycle in lower case in the button tooltips.
- Use ConfigMgr terms in the window text, the guide and the module description.
- Rename the first action button to Machine Policy Cycle... in the dialogs and the guide.
- Size grid columns to their text; long text shows an ellipsis and a tooltip.
- Retake the guide images that show the changed text.
- Add tooltips to buttons and fields.

### Fixed

- Inspect a device and open the collection browser with two queries, not one call per collection.
- Add a guard test against stopping processes by command-line pattern or name.

## [2026.11.18.0018] - 2026-11-18

## 14 changes: filtered deployment and update reads, limited name search, Cancel

### Changed

- Open maximized at 1920x1032; sidebar 36 px, buttons and boxes 26 px, rows 24 px.
- Make the capture the check run: maximize, sample colors, print a verdict.
- Retake all guide images maximized at 1920x1032.

### Added

- Add a window test that reads the drawn grid column header text of every view in both themes.
- Add 1080p density and vacant-space window tests and a guide image producer guard.
- Add the test plan.
- Add shell logic, script contract and start-up tests for the start script.
- Add a Cancel button to the progress overlay of the load: it stops the running read without blocking the window, drops the background runspace and leaves the data of the last load as it was.

### Fixed

- Give an open action result notice the new theme when the theme toggles: the notice is not modal and kept the old colors. A window test toggles the theme with a dialog open.
- Guard the buttons of the vendored SuiteCommon dialogs: the check no longer skips them, and the vendored SuiteCommon gives its dialogs ThemedButtonStyle.
- Vendor SuiteCommon with the atomic settings save: the settings file is written to a temp file and replaced in one step, so a failed write cannot leave it truncated.
- Capture tool lock follows D-16: the lock text is owner|pid|start, a lock is stale only after 30 minutes with no running owner process, a live owner lock is never removed, a removed lock is reported, and the holder refreshes it.
- Read the deployments and the required updates of a device with a query that names its collections and update IDs, not the whole site; list the systems of a collection with a count and only the first rows from the site, and retry transient faults.
- Search devices by name with a query on All Systems with a LIKE filter and a limit, not Get-CMDevice, so a pattern on a large site returns only the first rows and the count.

## [2026.11.15.0017] - 2026-11-15

## 38 guide images retaken, disabled controls dim

### Changed

- Treat disabled controls as exempt from 4.5:1 text contrast and require them to look dimmed.
- Dim disabled text boxes, combo boxes and sidebar buttons; retake the changed guide images.

## [2026.11.15.0016] - 2026-11-15

## 44 guide images retaken with blue pressed buttons

### Changed

- Retake all guide images after the button and title bar changes.
- Sync SuiteCommon: caption text and button templates in the message box and confirm dialog.
- Sync SuiteCommon: light blue inactive title bar, explicit hover and pressed button fills.
- Keep primary buttons blue and secondary buttons gray when pressed, in every window.

### Added

- Add a README image guard and Sync-ReadmeImages.ps1 to keep README images current.
- Check dialog bodies, inputs and title bars against the theme in Chrome.Window.Tests.ps1.
- Measure pressed and hover fills of a dialog button in ButtonStates.Window.Tests.ps1.
- Close stray windows after each window test call, with a headless guard for it.

## [2026.11.14.0015] - 2026-11-14

## 45 guide images retaken with 1 px gray button borders

### Added

- Add ButtonStates.Window.Tests.ps1: hover, focus and pressed button contrast in both themes.
- Add Chrome.Window.Tests.ps1: title bar, bold button text and button borders of every window.

### Changed

- Retake all 45 guide images on the lab with 1 px gray button borders.
- Let the capture use any application type when the chosen application is not an MSI.
- Vendor the SuiteCommon window test helpers.
- Share one STA session across all window test files of a Pester run.

### Fixed

- Sync SuiteCommon so message box, collection picker and confirm dialog buttons have 1 px borders.

## [2026.11.14.0014] - 2026-11-14

## 3 fixes for button borders, guards and plain ASCII sources

### Fixed

- Show button borders at 1 px in gray, with no heavy black border.
- Add guards for button styles, muted text brushes and the dialog theme call.
- Make PowerShell sources and the files they read plain ASCII, with an encoding guard.

## [2026.11.14.0013] - 2026-11-14

## 4.5:1 contrast for the inactive title bar in both themes

### Changed

- Show inactive title bar text in white at 4.5:1 contrast or more in both themes.
- Use shared border and disabled-text styles for text boxes, combo boxes and grid headers.
- Show test windows at 80,80 when SUITE_VISIBLE_WINDOWS is 1, for visible runs.

## [2026.11.13.0012] - 2026-11-13

## 1 footer that shows the site and the site server

### Fixed

- Restore the SemiBold weight of the page title, the progress title, the log header, the running actions header, the device count and the Options headers. The light theme change had made them bold. Only field titles and the app title are bold.

### Added

- Add FontWeight.Guard.Tests.ps1 and FontWeightGuardHelpers.ps1. They fail when a bold weight is set on a label that is not a field title or an app title, in XAML, in the XAML of the scripts and in code that sets a weight at run time.
- Show the site code and the site server in the footer, at the right end: `Site XYZ`, a middle dot, and `sms01.example.com`. The footer shows `Site not set` before you set them. The text is read-only. Select it to open Options. The footer refreshes after the window loads, after the Options dialog closes and after an inspection.
- Add Footer.Guard.Tests.ps1. It checks the footer status element, the shared footer font, the footer calls, that every footer call sits in a try statement, and that the site server is editable only in the Options dialog. It has bad-sample tests.
- Add a bad-sample test to FontWeight.Guard.Tests.ps1: a bold label before a panel that holds an input is not a field title.

### Changed

- The site server box on the Inspect bar is read-only. It shows the site server from Options. You change the site server only in Options. The messages that asked for a site server in the Inspect bar now name Options.
- Use the shared footer style of SuiteCommon for the status text, in both themes. The status element has no font setting of its own.
- Refresh the vendored SuiteCommon library to release 2026.11.13.0082.
- Tighten the field title rule of FontWeightGuardHelpers.ps1. A label counts as a field title only when an input follows or precedes it directly, or shares its grid row.
- Update the README text and the user guide text. Retake the images of the user guide, with the footer, and the four images that were missing: apps-context-menu, apps-uninstall-confirm, updates-context-menu and start-console-missing.

## [2026.11.13.0011] - 2026-11-13

## 4 fixes for the light theme and the buttons

### Fixed

- Show white text on every blue control in the light theme.
- Show bold 14 pt titles before the device box and the site boxes.
- Show a fixed message for each failure and keep the reason in the logs.
- Give every button one themed style with a hover border.

### Changed

- Write every title and label in Title Case, in bold.
- Keep the look of message boxes from the shared theme until the theme changes.
- Test the hover, focus, pressed and selected states in both themes.
- Retake the guide images in both themes.
- Retake the guide images that show the Last hardware inventory fact.
- Make the guide capture safe on a shared lab computer.
- Add options to capture only named guide sections or images.

## [2026.11.11.0010] - 2026-11-11

### Fixed

- Show the hardware scan time of the site inventory record (`SMS_G_System_WORKSTATION_STATUS`) as the **Last hardware inventory** fact of the site record. On the lab on 2026-11-10 the `Get-CMDevice` value kept the date of an older report for hours after the site loaded a new full report. The fact ends with "(device local time)". The site stores this time as the local clock time of the device, with no zone, and the tool does not convert it.
- Use the same read for the fact and for the inventory check. The tool adds no query.
- When the class has no row for the device, show the `Get-CMDevice` value in UTC and say in the fact that it can lag a processed report. Microsoft Learn does not document the cause of the lag.
- Name the source of the fact in the JSON export, in `LastHardwareInventorySource`. The panel, the text report, the HTML export and the JSON export show the same value.

## [2026.11.11.0009] - 2026-11-11

## 2 Close with open actions, and two text fixes

### Fixed

- End the process by an explicit exit after Close anyway with a run open, when the script owns the process (started with `-File`, as the suite launcher does). The end of Windows PowerShell waits for an open remoting call. In an isolated test, a process with a held call stayed until the call returned (38 s of a 40 s hold); the explicit exit ended it in 2.3 s. In the app on CLIENT01 and on DC01 the process ended after 2.7 s with and without this change, so the long wait was not reproduced in the app. An earlier desktop check saw 70 s in 3 of 6 samples; its cause is not known.
- Do not end the process when an admin runs the script inside a console. The script returns as normal and the console stays open.
- Write the `CLOSED` line before the exit, as before. The `CLOSED` line still says that the result of the run is not known. The tool does not claim that the run stopped.
- Write "1 action is still running" in the close warning for one run. Write "2 actions are still running" for more runs.
- Show the version once in the Uninstall and Repair confirmation and in the log detail. The tool adds the version only when the display name does not hold it as a whole token. A version with trailing `.0` parts counts as equal to the shorter version.

## 1 Guide images for the actions and the live Applications panel

### Changed

- Retake 33 images of the user guide from release 2026.11.11.0008. The Applications panel images show the live columns (type and view) and the All, MSI and EXE filter, the sidebar shows Device list, and the version in the sidebar is current.
- Add images of the action buttons, the confirmation dialog, the running-actions list, the result window, the close warning, the right-click menus of the Applications, Updates and Collections panels, the uninstall confirmation, the collection browser and the Device list panel.
- Add the steps of these images to `tools/guide-capture/steps-guide.ps1`. The steps choose Dry run or Cancel and never Run, and a test checks that. The capture scrolls the window log to its first lines before an image that would show the account of an action result.
- Fix the capture harness: clear the site code for the device-only step, stop when an inspection read no applications (`Assert-Applications`), find the Not now button of a Windows restart prompt by its name (`Dismiss-RestartPrompt`), and select a named Microsoft Visual C++ runtime row for the uninstall images, with a guard that stops the capture on a Configuration Manager row.

## [2026.11.11.0008] - 2026-11-11

## 1 Device actions that run in the background

### Added

- Run an action on a device in its own background task. The window stays free: inspect other devices, search the device list and start actions on other devices while an action runs.
- Allow one running action for each device. The device key is the lower-case name without the text after the first dot, an IP address as it is, and the site resource ID when the inspection knows it. The tool refuses a second action on a device that has a running action, with the reason as tooltip or message.
- Give each run and each dry run an action ID, and write it on the `STARTED` line and on the result line of the action log.
- Show the running actions in a list under the Inspect bar, with the device, the action, the mode, the start time and the ID.
- Show the result of a run in a window that does not take the focus. Refresh the view only when it shows the device of the run.
- Warn when the window closes while actions run: the tool stops waiting, and a run on a device can stop before it is complete. The default button is Wait. Write a `CLOSED` line with the ID for each open run.

### Changed

- Write exactly one result line for each run, before the window updates. A run that returns no result or more than one result gets a `FAILED` line that says so. A run whose work ended without the Done flag counts as ended.
- Write the action ID as the second field of each action log line, after the time.
- Keep the changes of the site (add to and remove from a collection) on the exclusive path with the progress panel.

## [2026.11.10.0007] - 2026-11-10

## 1 Applications panel that shows the uninstall keys of the device live

### Changed

- Show one row for each uninstall registry key of the device, with its type and view.
- Uninstall and repair an application from its uninstall key, not from the client policy.
- Run MSI products with msiexec, and EXE entries with their quiet uninstall string.
- Turn Uninstall and Repair off, with the reason as tooltip, when the key does not allow them.
- Filter the Applications panel by type: All, MSI or EXE.
- Show the version, publisher, install date, type and key name in the HTML report.

### Removed

- Remove the Status column, its filter values and the Inventory version column.
- Remove the rows of Configuration Manager applications from the Applications panel.

## [2026.11.10.0006] - 2026-11-10

## 9 actions that change a device or the site, each with a dry run and an action log

### Added

- Add an Enable actions switch that is off at each start.
- Confirm each action in a dialog that shows the device count.
- Run a dry run of each action before the real run.
- Write each run and dry run to a separate action log.
- Request and evaluate machine policy on the device.
- Start a full hardware inventory on the device.
- Flag a corrupt site inventory.
- Repair a corrupt site inventory with a full hardware inventory.
- Install selected or all pending software updates from the Updates panel.
- Uninstall a Configuration Manager application from the Applications panel.
- Repair a Configuration Manager application from the Applications panel.
- Remove the device from a collection, for a direct membership rule only.
- Add the device to a collection that you pick in a collection browser.
- Find devices of the site by name or collection in the Device list panel.
- Write the full report of each inspection to the log file.
- Open the log file with Open log file.

### Changed

- Show the membership rule of each collection, in the window and in the HTML report.
- List installed Configuration Manager applications as their own rows in the Applications panel.

## [2026.11.10.0005] - 2026-11-10

## 36 user guide images retaken from the fixed window

### Fixed

- Show the app name, not Options, in the message boxes of the Options dialog.
- Meet 4.5:1 text and 3:1 border contrast in both themes, disabled buttons included.
- Use the signed-in account, not a credential, when the site server is this computer.
- Remove the cmdlet warning about the Name wildcard from the command-line report.

### Added

- Add window tests for titles, centering, contrast and clipping. CI runs them.
- Add capture scripts in tools/guide-capture. One command takes all images again.

### Changed

- Correct the user guide against the code.
- Retake all 36 images of the user guide.

## [2026.11.07.0004] - 2026-11-07

## 1 user guide ships with the release

### Added

- Add the user guide (docs/index.md) with images of the running window.

## [2026.11.06.0003] - 2026-11-06

## 1 data access that uses the supported ConfigurationManager cmdlets

### Changed

- Read the site facts with the ConfigurationManager cmdlets (Get-CMDevice, Get-CMDeviceCollection, Get-CMDeployment, Get-CMSoftwareUpdate). The tool needs the Configuration Manager console on the computer.
- Read the installed applications, the collection memberships and the required updates of the device with Invoke-CMWmiQuery, because no cmdlet returns them.
- Require the site code when a site server is set. The tool no longer asks the SMS Provider for it.
- Keep the facts from the device itself live (WinRM and CIM on the device).

### Added

- Stop with a plain message at start when the console is not installed.
- Add Test-DeviceInspectorConsole.

## [2026.11.06.0002] - 2026-11-06

## 1 defect fixed that the user guide found

### Fixed

- Check the input of `Invoke-DeviceInspector.ps1` first. A device name that is not valid stops the script with one message, the same text as the window, and exit code 1. Before, a second error came from the report step.

## [2026.11.06.0001] - 2026-11-06

## 5 read-only panels for one device

### Added

- Open a window that shows one device in five panels.
- Show the device facts: operating system, client health and site record.
- Compare the installed applications of the device with the site inventory.
- List the updates that the site requires and the updates pending on the device.
- List the collections of the device and the deployments that target them.
- List the parts of the inspection that failed, and keep the other parts.
- Export the inspection as JSON or as an HTML report.
- Keep the command line script `Invoke-DeviceInspector.ps1`.
