# Client Updates page

The Client Updates page lists the software updates that the Configuration Manager client of the inspected device knows, and the scan status of its update store. It can start the install of required updates.

## What it does

The **Show** box has two parts:

- **Client Updates** lists the updates of the client (`CCM_SoftwareUpdate` in `root\ccm\ClientSDK`). Each row shows the article ID, the compliance, the status, the progress, the deadline (UTC), an error and the title. The detail box below the list shows the publisher, the bulletin ID, the description, the link, the date from which the update is available, the outcome and the update ID.
- **Scan Status** lists the scan state of each update in the update store of the client: the article ID, the bulletin ID, the status, the scan time (UTC), the language and the title.

**List Updates** reads the part that the box shows. The read goes to the device over WinRM and needs no SMS Provider.

![The Client Updates page of CLIENT01 with no update rows, because the device has no pending update](../images/client-updates-page.png)

## When to use it

Use it when the Updates panel shows a missing update and you want to see what the client itself knows about it, or when you must start the install of required updates on one device.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md).
- For an install: **Enable Actions** is on. See [Actions](actions.md).

## Steps

### List the updates

1. Select **Client Updates** in the sidebar.
2. Select **List Updates**. The summary line shows how many rows the list shows, and how many the client gave.
3. Type text in the filter box to keep the rows that hold it.
4. Select **Required Only** to hide the updates that the device does not need.
5. Select a row to read its details.

### View the scan status

1. Pick **Scan Status** in the **Show** box, then select **List Updates**.
2. Select **Missing Only** to show only the updates that the scan reports as missing.
3. Select **Hide Duplicates** to show one row for each update.

![The Scan Status part of the Client Updates page](../images/client-updates-scan-status.png)

### Open a client log

Right-click a row of the list, select **Open Log**, then pick `UpdatesDeployment.log`, `UpdatesHandler.log`, `WUAHandler.log` or `ScanAgent.log`. The Logs panel opens with that log.

### Install updates

1. Turn on **Enable Actions**.
2. Select a row, or more than one row, of the list. Select **Install Selected...**, **Install All Required...** or **Install All Mandatory...**. The last button installs every required update that has a deadline.
3. The confirmation names the updates by article ID and title, and says that the device can restart as the deployments set. Select **Run**, **Dry Run** or **Cancel**.

The client installs only the update IDs that the confirmation shows. A selected update that the device does not require stops the action with a line in the window log.

### Client Updates page in the light theme

![The Client Updates page in the light theme](../images/client-updates-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Show box | Client Updates | The part of the page. |
| Filter box | Empty | The text that a row holds. |
| Required Only | Off | Hides the updates that the device does not need. |
| Missing Only | Off | Scan Status: shows the updates that the scan reports as missing. |
| Hide Duplicates | Off | Scan Status: one row for each update. |

## Limits

- The list shows what the client holds now. It does not ask the site.
- An install starts the client install. The page does not wait for the end. List the updates again to see the progress.
- A new inspection of another device clears the list.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The software updates were not read. | The device did not answer over WinRM, or the client is not installed. The log file has the reason. | Check WinRM and the client on the device. |
| Install updates: select a row. | **Install Selected...** ran with no row selected. | Select a row. |
| Install updates: a selected update is not required by the device. | The row is not required. | Select a required row. |
| Install updates: the list has no update of this kind. | No required or mandatory update is in the list. | List the updates again. |

## Links

- [Software updates in Configuration Manager](https://learn.microsoft.com/intune/configmgr/sum/understand/software-updates-introduction): Describes software updates and the client scan.
