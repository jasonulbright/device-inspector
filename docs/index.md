# Device Inspector documentation

Device Inspector shows the operating system, client health, discovery data, hardware inventory, applications, deployments, updates, collections, baselines, services and processes of one device. The data comes from a Configuration Manager site and from the device itself. The inspection only reads. The actions change the device or the site only when **Enable Actions** is on. This page links every page of the documentation.

## Start

- [Getting started](getting-started.md): install, set the SMS Provider, inspect the first device.

## Core

- [Window, connection and home page](core/window.md): Connect, Alternate Credentials, recent devices, port and SSL, the home page, page search, first setup, start arguments.
- [Inspect bar](core/inspect.md): the device name, the SMS Provider, Site Only, Inspect and the checks before a run.
- [Device List](core/device-list.md): find devices of the site by name or collection, and inspect one.
- [Device panel](core/device.md): the operating system, the client health, the discovery data and the hardware inventory.
- [Device Details page](core/device-details.md): hardware, client events, client agent settings, power settings, collection variables, discovery data and the Group Policy result.
- [Applications panel](core/applications.md): the uninstall keys of the device, live, with a filter and Uninstall and Repair.
- [Deployments page](core/deployments.md): application, package and task sequence deployments of the client, and installed software details.
- [Updates panel](core/updates.md): the updates that the site requires and the updates pending on the device.
- [Device Lookup page](core/lookup.md): find a device by name, serial number, MAC address or user, list the collections, and change the members of a collection for a list of devices.
- [Report page](core/report.md): a short health report of the device, with an export to HTML or text.
- [Client Updates page](core/client-updates.md): the software updates and the scan status that the client knows, and the install of required updates.
- [WMI Browser page](core/wmi.md): the classes and instances of a WMI namespace on the device, and named queries.
- [User Applications page](core/user-apps.md): the applications of a signed-in user, with install, uninstall, repair and request approval.
- [Execution History page](core/history.md): the run history of programs, with delete and restore.
- [Maintenance Windows page](core/windows.md): the maintenance windows of the client, the calendar, and local windows.
- [Status Messages page](core/messages.md): the status messages that the site holds for the device.
- [Event Monitoring page](core/monitor.md): the client events of the device while they happen.
- [Maintenance page](core/maintenance.md): client maintenance actions, repairs, client install and remove, and DCOM permissions.
- [Remote Access page](core/remote.md): the WinRM state, Remote Control and a PowerShell console.
- [Scripts page](core/scripts.md): the script library, your own scripts, and a run on one device or a list of devices.
- [Action Catalog page](core/catalog.md): the built-in actions and the action packs.
- [Tools page](core/tools.md): the tools and folders for the device.
- [Collections panel](core/collections.md): the collections of the device and the deployments that target them.
- [Baselines page](core/baselines.md): the configuration baselines of the client, their configuration items and Evaluate.
- [Services page](core/services.md): the Windows services of the device, with start, stop, restart and startup type.
- [Processes page](core/processes.md): the processes with their owner, with stop and start.
- [Health page](core/health.md): the client health report, the client checks and the client components.
- [Client Actions page](core/client-actions.md): the client actions and the action history of the device.
- [Logs panel](core/logs.md): the client logs of the device, read over WinRM, with the text of each error code.
- [Cache panel](core/cache.md): the content in the client cache of the device, and the delete of one item.
- [Problems panel](core/problems.md): the parts that failed, and what a failed part leaves.
- [Endpoint Protection page](core/endpoint-protection.md): the Microsoft Defender Antivirus state, scans and real-time protection.
- [App-V 4.6 page](core/app-v.md): the App-V 4.6 applications and packages of the device.
- [Program Update page](core/program-update.md): check for a newer version and install it.
- [Export](core/export.md): Export JSON and Export HTML.
- [Actions](core/actions.md): Enable Actions, the confirmation, the dry run, the action log, and each action.
- [Options dialog](core/options.md): the SMS Provider, the site code, the theme, the script trust, the client reinstall values, the update check and About.
- [Command line](core/command-line.md): `Invoke-DeviceInspector.ps1`, its parameters and its output.

## Reference

- [Module functions](reference/module-functions.md): the functions for tasks that have no page in the window.
- [Read-only design](reference/read-only-design.md): what the tool reads, how the inspection stays read only, how the actions are kept apart, and the limits.
- [Data sources](reference/data-sources.md): the cmdlet or device read behind each property, with the lab comparison.
- [Settings](reference/settings.md): every setting with its default and where it is stored.
- [Permissions](reference/permissions.md): the rights that each part needs.
- [Network](reference/network.md): every outbound call.
- [Files and logs](reference/files-and-logs.md): every folder and file that the tool writes.
- [Keyboard](reference/keyboard.md): the Tab order and the keys.
- [Error messages](reference/error-messages.md): message, cause and fix.
- [Glossary](reference/glossary.md): the terms of the tool.

## External references

- [External references](external-references.md): Microsoft Learn pages for each feature.

## Troubleshooting

- [Troubleshooting](troubleshooting.md): the most common messages with cause and fix.

## Retake the captures

The images in `docs/images` come from one command. Run it on a computer with PowerShell remoting to a lab workstation. The lab workstation needs the Configuration Manager console and an interactive session of the lab account. The command copies the tool there, runs the steps in that session through a scheduled task, and copies the images back. It replaces only the images that are already in `docs/images`. To also add a new image, add `-AddNew`. It stops and replaces no image when a step fails, when an image of the guide is missing, or when the run does not finish in `-Minutes` minutes (default 20). One capture runs at a time on a lab workstation: the command takes the lock file `C:\guide\capture.lock` and waits while another capture holds it (`-LockWaitMinutes`, default 90). It works in its own folder `C:\guide\device-inspector` and its own scheduled task. At the end, it removes the scheduled task, its folder and the lock. It never removes `C:\guide`.

```powershell
.\tools\guide-capture\Invoke-GuideCapture.ps1 -CredentialScript <credential script> -Target <lab workstation> -LogonUser <domain\account> -SmsProvider <SMS Provider> -SiteCode <site code> -Device <client device> -SecondDevice <server device>
```

The credential script sets `$LabCredential`. Keep it outside the repository. The images of the `-SecondDevice` server end with `-server`. `-UnreachableDevice` names a device that does not exist, for the images of an unreachable device. The default is `no-such-device`. The steps are in `tools/guide-capture/steps-guide.ps1` and `tools/guide-capture/steps-console-missing.ps1`.

The images of the uninstall menu need an MSI row with the Uninstall entry on. Add `-UninstallApp` with the name of such an application when the workstation lists the default (Microsoft Visual C++ 2022 X86 Minimum Runtime) as a system component. The capture never runs the uninstall: it chooses **Cancel**.

Every image that `README.md` shows is a file of `docs/images`. A README image that is only a copy of a capture image goes in `tools/guide-capture/readme-images.json` (README path to `docs/images` file). After a capture, run `tools/guide-capture/Sync-ReadmeImages.ps1` to copy the images over the README copies. `Tests/Readme.Images.Guard.Tests.ps1` checks that every README image is current.

The capture maximizes the main window on the 1080p session of the lab account (the design size, D-20) and takes the images in both themes. It is also the check run (D-21): it samples the text color of blue buttons from the screen, and it prints one verdict line, `Capture verdict: PASS. Images produced N, probe samples M, warnings W, errors 0.` A full run writes `tools/guide-capture/produced-images.json`. `Tests/GuideImages.Guard.Tests.ps1` fails for a guide image that no capture run produced.

To retake a few images, add `-Section` with the names of the sections that make them, and `-Image` with the image names (without `.png`). Only the named sections run, and only the named images are copied. A section uses the state that the sections before it leave, so name every section that the images need, in the order of the steps file. The section `action menus` makes the uninstall images and needs an application row that the capture can uninstall: leave it out when the workstation has none. The script stops before it connects when a section name is wrong.
