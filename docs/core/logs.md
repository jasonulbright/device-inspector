# Logs panel

The Logs panel reads the client logs of the inspected device. It lists the log folder of the Configuration Manager client and shows the last lines of one log as entries, with the text of each error code. It changes nothing on the device.

## What it does

**List Logs** reads the log folder of the client on the device over WinRM. The folder is the `LogDirectory` value of `HKLM\SOFTWARE\Microsoft\CCM\Logging\@Global`. When the value is missing, the folder is `CCM\Logs` in the Windows folder. The list shows each `.log` file, and each `.lo_` file (the older copy that the client keeps when a log rolls over), newest first.

Select a log to read its last lines. The panel reads the CMTrace format and the older format with `$$<` parts. A message that runs over more than one line is one entry. Each entry shows the time, the type, the component, the message and the text of the first error code in the message (`0x` and eight hex digits).

![The Logs panel with the log list of CLIENT01](../images/logs-page.png)

## When to use it

Use it when a panel shows that something failed on the device, for example an application that did not install or an update with an error code, and you want the log lines behind it without a remote desktop session.

## Requirements

- An inspection of the device. The panel reads the device that the last inspection named.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md). The panel needs no SMS Provider.

## Steps

### View a log

1. Inspect the device.
2. Select **Logs** in the sidebar.
3. Select **List Logs**. The summary line names the folder and the number of logs.
4. Select a log from the list. The entries show below the list, oldest first.
5. Select an entry. Its full message, with its line breaks, shows below the entries.

### Filter the entries

- Type text in the filter box. The panel keeps the entries whose message, component or error text holds the text. Case does not matter. Type an error code, for example `0x87D00324`, to find every line with it.
- Pick **Warnings and Errors** or **Errors** in the type box to hide the information lines.

### Read more lines

Pick **Last 500 Lines**, **Last 2000 Lines** or **Last 10000 Lines**. The panel reads the selected log again.

### The Logs page in the light theme

![The Logs panel with the log list in the light theme](../images/logs-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Lines box | Last 2000 Lines | How many lines the panel reads from the end of the log. |
| Type box | All Entries | Which entries the grid shows. |
| Filter box | Empty | The text that the shown entries hold. |

## Limits

- The time of an entry is the local time of the device as the log holds it. The panel shows it with no zone.
- The panel reads only the end of a log. When the first line read is in the middle of a message, the first entry holds only the end of that message.
- The panel reads the log folder of the client only. It does not read the setup logs under `C:\Windows\ccmsetup\Logs`.
- A new inspection of another device clears the list.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The logs were not listed. Check that the device is on and that WinRM is on. | The device did not answer over WinRM. The log file has the error. | Check the name, the network and WinRM on the device. |
| `<device>` has no log folder | The client is not installed, or the folder in the registry does not exist. | Check the client on the Device panel. |
| `<log>` is no longer on `<device>`. | The client rolled the log over or deleted it after the list was read. | Select **List Logs** again. |

## Links

- [Log files reference](https://learn.microsoft.com/intune/configmgr/core/plan-design/hierarchy/log-files): Describes the log files of the Configuration Manager client and their folder.
- [Get-Content](https://learn.microsoft.com/powershell/module/microsoft.powershell.management/get-content): Describes the Tail parameter that the panel uses.
