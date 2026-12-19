# Services page

The Services page lists the Windows services of the inspected device and their role for the Configuration Manager client. With **Enable Actions** on, it starts, stops and restarts services and changes their startup type.

## What it does

**List Services** reads the services of the device over WinRM. Each row shows **Name**, **Display Name**, **State**, **Startup Type**, **Client Role** and **Outcome**. **Client Role** is Client, Prerequisite or Dependency of the Configuration Manager client, or empty. The box below the list shows the binary path, the account, the process ID and the dependencies of the selected service.

![The Services page of CLIENT01](../images/services-page.png)

## When to use it

Use it when the client or one of the services that it needs does not run.

## Requirements

- An inspection of the device. The page reads the device that the last inspection named.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md). The page needs no SMS Provider.

## Steps

### List and filter the services

1. Inspect the device.
2. Select **Services** in the sidebar.
3. Select **List Services**.
4. Type in the filter box to narrow the list. Separate terms with commas. A term with `*` or `?` is a pattern, for example `ccm*, bits`. Other terms match any part of the name or the display name.
5. Select **Client-Related Only** to show only the services of the client and its dependencies.

Double-click a row to list the services again.

### Change a service

1. Turn on **Enable Actions**.
2. Select one or more rows, then right-click.
3. Select **Start...**, **Stop...**, **Stop with Dependent Services...**, **Restart...** or **Restart with Dependent Services...**. To change the startup type, select an entry below **Startup Type**: **Automatic...**, **Automatic (Delayed Start)...**, **Manual...** or **Disabled...**.
4. Review the confirmation. It names the services and their state. It adds a warning for some changes of `CcmExec` and `Winmgmt`, and for **Disabled...**.
5. Select **Dry Run** or **Run**. See [Actions](actions.md).

**Copy Binary Path** and **Copy Row as JSON** copy to the clipboard. They change nothing.

### Services in the light theme

![The Services page in the light theme](../images/services-light.png)

## Options and settings of this page

| Control | Effect |
|---|---|
| Filter box | Narrows the list. The tool saves the text. |
| **Client-Related Only** | Hides the services with no client role. |

## Limits

- A stop or a restart is refused when running services need the selected service. Use the entry with **Dependent Services**.
- A stop or a restart is refused when it would stop WinRM, or when the service does not accept a stop.
- A stop or a restart of CcmExec, smstsmgr, Winmgmt, msiserver, wuauserv or BITS is refused during a task sequence, client setup or an installation.
- A restart of CcmExec is refused only while a client setup, client repair or task sequence process or Windows Installer runs. A stuck state that the client reports gives a warning in the steps.
- A change of the startup type does not start or stop the service. The tool does not disable WinRM.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The services were not listed. Check that the device is on and that WinRM is on. The log file has the reason. | The device did not answer. | Check the name, the network and WinRM. |

## Links

- [StopService method of the Win32_Service class](https://learn.microsoft.com/windows/win32/cimwin32prov/stopservice-method-in-class-win32-service): Describes the stop request and why dependent services can block it.
