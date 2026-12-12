# Updates panel

The Updates panel says why the device is not up to date. It also lists the updates that the site requires for the device and the updates that are pending on the device.

## What it does

A row from the site (**Site**) comes from the update compliance status of the site. A row from the device (**Device**) comes from the pending updates in the client policy.

## When to use it

Use it to see why a device is not up to date, which updates it still needs, and which of them the client already knows.

## Requirements

An inspection that read the site, the device or both.

## Steps

### View the list

1. Select **Updates** in the sidebar.
2. Review the verdict line above the list, and the findings below it.
3. Review the columns: **Source**, **Article**, **Severity**, **State**, **Deadline (UTC)** and **Title**.

![The Updates panel of the workstation, with the verdict line above the list](../images/updates-panel.png)

The workstation in the image has no required update, so the list is empty. The next image shows a server with rows.

A **Site** row with the state `Required (superseded)` is an update that a newer update replaces. The site still lists it. Expired updates are left out.

A **Device** row has the evaluation state of the client, for example `None`. The severity and the deadline are empty when the client policy has no value.

![The Updates panel of a server, where only superseded updates are listed as required](../images/updates-server.png)

### The right-click menu

A right-click on a row opens **Install Selected Pending Updates...** and **Install All Pending Updates...**. They need **Enable Actions**. An entry that is off shows the reason as its tooltip. See [Actions](actions.md#install-pending-updates).

![The right-click menu of the Updates grid. Both entries are off, because the device lists no missing update](../images/updates-context-menu.png)

### Updates panel in the light theme

![The Updates panel of the server in the light theme](../images/updates-light.png)

## The update verdict

The first line of the panel is the verdict. It is the first cause in the table below that applies to the device. Below it, the panel shows the detail of that cause, then one line for each other cause that applies. A line names at most 10 articles. The JSON export holds all of them.

| Order | Cause |
|---|---|
| 1 | The site has no record of the device, or the client is not installed. |
| 2 | The device was not read. The verdict then gives only the site data: the number of required updates and of software update deployments. |
| 3 | The SMS Agent Host (`CcmExec`) service is not running. |
| 4 | Software updates are off in the client settings. |
| 5 | The client recorded no software update scan time, or the recorded time is more than 7 days old. The time does not show that the scan was successful. |
| 6 | The client lists no pending update, and the site requires no update, lists only superseded updates as required, or has no software update state for the device. |
| 7 | A restart is pending. |
| 8 | An update failed to install. The line gives the error code, with its text in parentheses when the code has one. The text comes from the ConfigMgr console on the computer that runs the tool. |
| 9 | An update waits for a maintenance window. The line gives the start of the next window. The tool uses the software update windows. When the device has none, it uses the windows for all deployments. |
| 10 | An update downloads, installs, waits for a user, waits to retry, waits for orchestration or waits for presentation mode to end. |
| 11 | The site lists a required update that the client does not list. The detail gives the possible causes: the update is installed and the site status is old, no deployment includes it, or the client did not receive the policy. The detail also says when no software update deployment targets the collections of the device. Superseded updates are not counted. |
| 12 | The deadline passed and no installation is in progress. |
| 13 | A deployed update has a later deadline, or no deadline. |

The tool does not give cause 6 when cause 4 applies, or when more than one device record has the name.

A part that was not read gives no cause. Review the **Problems** panel with the verdict.

The tool matches a site update to a client update by the update GUID. When one side has no GUID, it matches by the KB article ID.

## Options and settings of this page

| Column | Content |
|---|---|
| **Source** | `Site` or `Device`. |
| **Article** | `KB` and the article ID. |
| **Severity** | The severity from the site. Empty for a device row. |
| **State** | `Required`, `Required (superseded)` or the evaluation state on the device. |
| **Deadline (UTC)** | The deadline, when one exists. |
| **Title** | The update title. |

The grid is read only. A right-click opens a menu with **Install Selected Pending Updates...** and **Install All Pending Updates...**. They install updates on the device and need **Enable Actions**. See [Actions](actions.md#install-pending-updates).

## Limits

- The updates that the site lists as required come from the update compliance status of the site. They can lag the state on the device.
- The panel shows no per-device result of a deployment.
- The verdict is a reading of the collected data. It does not prove a cause. For cause 11, the site data can be older than the device data.
- The client lists an update only when a deployment of the update reached the device and the update applies to it.

## Troubleshooting

| Message or symptom | Cause | Fix |
|---|---|---|
| Only **Device** rows show. | **Site Only** was off and the site part failed, or the SMS Provider was empty. | Review the **Problems** panel. Set the SMS Provider in **Options**. |
| Only **Site** rows show. | **Site Only** was on, or the device did not answer. | Clear **Site Only**. Review the **Problems** panel. |

## Links

- [Software updates compliance](https://learn.microsoft.com/intune/configmgr/sum/deploy-use/monitor-software-updates): Describes how the site reports update compliance.
