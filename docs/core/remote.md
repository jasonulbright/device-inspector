# Remote Access page

The Remote Access page shows whether WinRM and Remote Control work on the inspected device. It turns on WinRM when it is off, starts the Remote Control viewer, and opens a PowerShell console to the device.

## What it does

**Read State** reads the WinRM state of the device over DCOM and the Remote Control settings of the device. The grid shows each value. The summary line says whether WinRM answers and whether Remote Control can start, with the reason when it cannot.

- **Turn On WinRM...** turns on WinRM on a device that does not answer. The tool connects over DCOM, records the present state and runs `Enable-PSRemoting`. When WinRM does not turn on, the device puts the recorded state back.
- **Restore Earlier State...** puts back the WinRM state that was recorded before the tool turned WinRM on.
- **Start Remote Control...** starts the Remote Control viewer on this computer for the device.
- **Open PowerShell Console...** opens a PowerShell window on this computer with a remote session to the device, with the account that the confirmation names. With [alternate credentials](window.md#use-alternate-credentials), the window uses that account for the connection.

![The Remote Access page of CLIENT01](../images/remote-page.png)

## When to use it

Use it when a device does not answer over WinRM, or when you need to see the screen of a device.

## Requirements

- An inspection of the device. A device name in the Inspect bar is not enough, also when WinRM does not answer.
- The Remote Control viewer (`CmRcViewer.exe`) from the Configuration Manager console for **Start Remote Control...**.
- **Enable Actions** is on for the four buttons with three dots.

## Steps

### View the state

1. Select **Remote Access** in the sidebar.
2. Select **Read State**.

### Start Remote Control

1. Turn on **Enable Actions**.
2. Select **Start Remote Control...**. The confirmation says that the client settings of the device decide whether the signed-in user must approve the session. The tool has no consent setting of its own.
3. Select **Run**, **Dry Run** or **Cancel**.

![The confirmation of Start Remote Control](../images/remote-control-confirm.png)

### Turn On WinRM

1. View the state. **Turn On WinRM...** is on only when WinRM does not answer.
2. Select **Turn On WinRM...**. The confirmation says that this opens a remote management connection and firewall rules on the device.
3. After a run, the page reads the state again.

### Open a console

Select **Open PowerShell Console...**. The confirmation says that commands in that window can change the device.

### Remote Access page in the light theme

![The Remote Access page in the light theme](../images/remote-light.png)

## Options and settings of this page

None.

## Limits

- The WinRM turn-on and the restore use DCOM. They need DCOM access to the device.
- A restore ends all remote PowerShell sessions on the device. The confirmation says so.
- The tool opens the viewer and the console. It does not hold their sessions.
- The page keeps the last launch in the action log. See [Actions](actions.md#the-action-log).

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The remote access state was not read. | DCOM did not answer. The log file has the reason. | Check the name, the firewall and DCOM access. |
| WinRM: read the state of the inspected device first. | A WinRM button ran before a read. | Select **Read State**. |
| Remote Control cannot start: `<reason>` | The viewer is missing, or the device settings do not allow it. | View the reason, then install the console or change the client setting. |

## Links

- [How to manage remote control](https://learn.microsoft.com/intune/configmgr/core/clients/manage/manage-clients-remote-control): Describes Remote Control, the client settings and the consent prompt.
- [Enable-PSRemoting](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/enable-psremoting): Describes the cmdlet that turns on WinRM.
