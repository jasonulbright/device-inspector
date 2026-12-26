# Tools page

The Tools page starts the Windows and Configuration Manager tools for the inspected device, and opens well-known folders of the device in File Explorer.

## What it does

**List Tools and Folders** reads two lists. The **Tool** grid shows each tool, whether it is available on this computer, and its program. The tools are Remote Desktop Connection, Computer Management, System Information, Remote Assistance Offer, Registry Editor, Event Viewer, Services, Resource Explorer, Status Message Viewer, Intel AMT KVM Viewer, Intel AMT Alarm Clock and Intel AMT Management Presence Server View. The **Folder** grid shows the name and the path of each folder of the device: `C$`, `ADMIN$`, **WMI Repository (WBEM)**, **Client Logs**, **Client Setup Logs**, **Windows Temporary Files** and **Windows Logs**. The summary line shows the last launch from the action log.

- **Start Tool...** starts the selected tool on this computer for the device. Resource Explorer opens at the device when the inspection has its resource ID. The tool you start can change the device.
- **Open Folder...** opens the selected folder of the device in File Explorer.

![The Tools page of CLIENT01](../images/tools-page.png)

## When to use it

Use it to open a console or a folder for a device without a type of the device name in each program.

## Requirements

- An inspection of the device.
- **Enable Actions** is on for **Start Tool...** and **Open Folder...**.
- Resource Explorer and Status Message Viewer come from the Configuration Manager console on this computer.
- The three Intel AMT tools need the programs `KVMView.exe`, `AlarmExt.exe` and `MPSView.exe` from the Intel vPro tools. Device Inspector does not include or download them. Put them in the `vPro` folder in the folder of Device Inspector. The tool starts each program with `-host <device>`.

## Steps

1. Inspect the device. Select **Tools** in the sidebar.
2. Select **List Tools and Folders**.
3. Select a tool, then select **Start Tool...**, or right-click and pick **Start Tool...**. The confirmation says that the tool starts on this computer for the device and that you can change the device with that program. Select **Run**, **Dry Run** or **Cancel**.
4. To open a folder, select it, then select **Open Folder...**. The confirmation names the path.
5. Right-click a folder row and select **Copy Row as JSON** to copy the rows as JSON text.

A tool that is not available has a message in the window log, and the button does nothing.

### Tools page in the light theme

![The Tools page in the light theme](../images/tools-light.png)

## Options and settings of this page

None.

## Limits

- The tool starts on this computer. The page does not hold the session.
- The Intel AMT tools run with the signed-in account and get no [alternate credentials](window.md#use-alternate-credentials). They were not tested with vPro hardware.
- A folder opens through the administrative share of the device (`C$` or `ADMIN$`). The account in use needs access to that share.
- A new inspection of another device clears the lists.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The tools and folders were not listed. | The read failed. The log file has the reason. | View the log file. |
| `<tool>` is not on this computer. Put the Intel vPro tools in this folder: `<folder>` | The Intel AMT program is missing. | Put the program in that folder. |
| Tools: select a tool. | **Start Tool...** ran with no row. | Select a row. |
| Tools: select a folder. | **Open Folder...** ran with no row. | Select a row. |

## Links

- [Resource Explorer](https://learn.microsoft.com/intune/configmgr/core/clients/manage/inventory/use-resource-explorer-to-view-hardware-inventory): Describes the hardware inventory view that the page starts.
