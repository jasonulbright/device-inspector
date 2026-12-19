# Problems panel

The Problems panel lists the parts of the inspection that failed. The other parts still ran.

## What it does

The tool reads many parts: the operating system, the client health, the applications, the pending updates, the discovery data and hardware inventory of the site, the inventory, the memberships, the deployments and the required updates. A failed part adds one line here. The other panels show what the other parts returned.

## When to use it

Use it when a panel is empty or incomplete.

## Requirements

An inspection.

## Steps

### Review the problems

1. Look at the **Problems** entry of the sidebar. It shows the count, for example **Problems (2)**. With no problem, it shows **Problems**.
2. Select **Problems**.
3. Review one line for each problem. A line starts with `Site:` or `Device:`, or with the name of the part.

![The Problems panel for a device that does not exist](../images/problems-unreachable.png)

The same lines are in the log, each with the word `problem:`.

With no problem, the panel says "No problems. Every part of the inspection ran." This covers only the sources that you selected. **Site Only** skips the device checks. An inspection with no SMS Provider skips the site checks.

![The Problems panel of a device with no problem](../images/problems-panel.png)

A server shows the same panel when all its parts ran.

![The Problems panel of a server with no problem](../images/problems-server.png)

### Problems in the light theme

![The Problems panel in the light theme](../images/problems-light.png)

## Options and settings of this page

### Messages of the parts

| Line starts with | Meaning |
|---|---|
| `Site: no device named <name> exists in site <code>.` | The site has no resource with that name. |
| `Site: <n> resource records share the name <name>. The first one is used.` | Several records have the same name. |
| `Device: the read failed. The log file has the reason.` | The device did not answer. The log file, and the **Problem detail** section of an export, hold the WinRM error. |
| `Device: Operating system: the read failed.`, `Device: Client details: the read failed.`, `Device: Client health: the read failed.`, `Device: Installed applications: the read failed.`, `Device: Client application policy: the read failed.`, `Device: Pending updates: the read failed.`, `Device: Software update client settings: the read failed.`, `Device: Last update scan: the read failed.`, `Device: Maintenance windows: the read failed.`, `Device: Restart state: the read failed.` | One part of the device read failed. Each line ends with "The log file has the reason." |
| `Device: Client health: the CcmExec service does not exist.` | The device has no ConfigMgr client. |
| `Update verdict: the check failed. The log file has the reason.` | The tool could not build the update verdict. |
| `Site required updates: the site gave no details for the required updates.` | The site has update status for the device but returned no update for any of the IDs. The account possibly has no rights to software updates. |
| `Site: Cannot open site <code> on <server>. ...` | The site drive did not open. No site data was read. |
| `Site: the read failed. The log file has the reason.` | The device lookup on the site (`Get-CMDevice`) failed. No site data was read. |
| `Site installed applications (<class>): the read failed.`, `Site collection membership: the read failed.`, `Site collection names: the read failed.`, `Site deployments: the read failed.`, `Site required updates: the read failed.` | One part of the site read failed. Each line ends with "The log file has the reason." |

## Limits

- The panel shows a fixed sentence for each failed part. The error text of the site or of WinRM goes to the log file and to the **Problem detail** section of the exports.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The WinRM client cannot process the request because the server name cannot be resolved. (in the log file) | The device name is wrong or the name does not resolve. | Check the name and the DNS. |
| Access is denied. (in the log file) | The account has no remote management right on the device, or no read right on the site. | Run the tool as an account with the rights in [Permissions](../reference/permissions.md). |

## Links

- [about_Remote_Troubleshooting](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_remote_troubleshooting): Describes how to fix remoting errors.
