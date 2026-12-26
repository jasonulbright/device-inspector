# App-V 4.6 page

The App-V 4.6 page lists the App-V 4.6 applications and packages of the inspected device. It loads, unloads, repairs and deletes them. A change needs **Enable Actions** and a confirmation.

## What it does

**Read App-V** reads the WMI namespace `root\microsoft\appvirt\client` of the device and the cache setting in its registry. The grid has the columns **Kind**, **Name**, **Version** and **Details**.

| Kind | Details |
|---|---|
| **Application** | The number of running copies, the last launch time and the path of the cached OSD file. |
| **Package** | The cached part in percent, whether the package is in use or locked, and its source. |
| **Cache** | **Cache Size Value** and **Cache Drive**, as the registry of the client holds them. |

## When to use it

Use it on a device with the App-V 4.6 client, to see the virtual applications or to reload one.

## Requirements

- An inspection of the device.
- The App-V 4.6 client on the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md).
- **Enable Actions** is on for **Load**, **Unload**, **Repair** and **Delete**. See [Actions](actions.md).

## Steps

### List the items

1. Select **App-V 4.6** in the sidebar.
2. Select **Read App-V**.

### Change one item

1. Turn on **Enable Actions**.
2. Select one **Application** or **Package** row.
3. Select **Load**, **Unload**, **Repair** or **Delete**. **Repair** is for an application only.
4. Select **Run**, **Dry Run** or **Cancel**.

The tool runs `sftmime.exe` of the App-V client on the device. A dry run checks that the item and the program are on the device, and starts nothing. After 600 seconds, the tool stops the program and the processes that it started. **Delete** removes the item from the client cache. A user cannot start it until it is added again.

The right-click menu has **Copy Row as JSON**.

## Options and settings of this page

None.

## Limits

- The page is for the App-V 4.6 client only. It does not read App-V 5.
- The page was tested on a fixture of the client, not on a real App-V 4.6 client.
- A new inspection clears the page.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The App-V 4.6 client is not installed on this device. | The WMI namespace of the client is missing. | None. The page needs the client. |
| The App-V client was not read. Check that the device is on and that WinRM is on. The log file has the reason. | The read failed. | Check the device and WinRM. |
| sftmime.exe of the App-V client is not on the device. Nothing ran. | The program is missing. | Repair the App-V client. |

## Links

- [Deploy App-V virtual applications with Configuration Manager](https://learn.microsoft.com/intune/configmgr/apps/get-started/deploying-app-v-virtual-applications): Lists the App-V versions that Configuration Manager supports.
