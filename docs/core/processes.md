# Processes page

The Processes page lists the processes of the inspected device with their owner. With **Enable Actions** on, it stops one process or starts a command line.

## What it does

**List Processes** reads the processes over WinRM. Each row shows **Name**, **Process ID**, **Owner**, **Session**, **Memory**, **Started (UTC)** and **Recent**. **Recent** is Yes when the process started in the last 60 seconds. The box below the list shows the parent process ID, the thread count, the path and the command line of the selected process.

![The Processes page of CLIENT01](../images/processes-page.png)

## When to use it

Use it to find a process that blocks an installation, or to start a program on the device.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md). The page needs no SMS Provider.

## Steps

### List the processes

1. Inspect the device.
2. Select **Processes** in the sidebar.
3. Select **List Processes**.
4. Type in the filter box. It matches any part of the name, the process ID, the path or the command line.

### Stop a process

1. Turn on **Enable Actions**.
2. Right-click one row, then select **Stop Process...**.
3. Select **Dry Run** to run the checks, or **Run**. Unsaved work of the process is lost.

### Start a command line

1. Turn on **Enable Actions**.
2. Enter the command line in the box below the list, then select **Start Process...**.
3. Select **Dry Run** or **Run**.

The process runs as the account of the connection: your account, or the [alternate credentials](window.md#use-alternate-credentials). No user at the device sees a window of it.

The right-click menu also has **Copy Command Line**, **Copy Executable Path** and **Copy Row as JSON**.

### Processes in the light theme

![The Processes page in the light theme](../images/processes-light.png)

## Options and settings of this page

None.

## Limits

- The tool does not stop a process that Windows needs, a process that Windows marks as critical, or the process that carries its own connection.
- The device refuses a stop when the process ID now belongs to another process.
- Give a full path when the program is not in the search path of the WMI service.
- The action log holds the program of a run only, not its arguments. The confirmation dialog shows the full command line.
- A command line with a tab or another control character does not start.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The processes were not listed. Check that the device is on and that WinRM is on. The log file has the reason. | The device did not answer. | Check the name, the network and WinRM. |

## Links

- [Terminate method of the Win32_Process class](https://learn.microsoft.com/windows/win32/cimwin32prov/terminate-method-in-class-win32-process): Describes the stop of a process.
