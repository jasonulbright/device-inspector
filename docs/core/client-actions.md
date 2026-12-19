# Client Actions page

The Client Actions page starts one client action on the inspected device and shows the action history of that device.

## What it does

The upper list holds the actions, with the client log that shows the progress and the warning of each action. The lower list, **Action History of This Device**, shows the last 20 runs on the device from the action log.

The buttons **Machine Policy Cycle...** and **Full Hardware Inventory...** are on the [Device panel](device.md). See [Actions](actions.md).

![The Client Actions page of CLIENT01](../images/client-actions-page.png)

## When to use it

Use it to start a client cycle or a repair step on one device.

## Requirements

- An inspection that reached the device, and **Enable Actions** on to run an action.
- An account with the rights in [Permissions](../reference/permissions.md).

## Steps

1. Inspect the device.
2. Select **Client Actions** in the sidebar.
3. Turn on **Enable Actions**.
4. Select an action, then select **Run Action...**. You can also right-click the row and select **Run Action...**.
5. Select **Dry Run** to list the steps, or **Run**.

Select **Open Log** to view the client log of the selected action on the [Logs panel](logs.md). Select **Refresh History** to show the latest runs.

## The actions

| Action | What it does |
|---|---|
| Machine Policy Request, Machine Policy Evaluation, Machine Policy Agent Cleanup, Machine Policy Validation | Starts the machine policy schedule of that name on the client. An evaluation can start a required deployment. |
| User Policy Request, User Policy Evaluation, User Policy Agent Cleanup, User Policy Validation | Starts the user policy schedule for each signed-in user. The action fails when no user is signed in. |
| Application Deployment Evaluation | Evaluates application deployments. It can start installs. |
| Software Updates Scan | Starts the software update scan. |
| Software Updates Deployment Evaluation | Evaluates update deployments. It can start an update installation. |
| Hardware Inventory, Software Inventory, Discovery Data Record (Heartbeat), File Collection, IDMIF Collection | Starts the inventory, discovery or file collection schedule. File Collection uploads files to the site. |
| Full Software Inventory | Resets the software inventory state, so the client sends a full report. |
| Policy Reset | Deletes all local policy. The client can run deployed programs again. |
| SMS Agent Host Restart | Restarts the client service. Client work that is in progress stops. |
| `Group Policy Update (Computer)` | Runs `gpupdate.exe /target:computer /force` on the device. |
| Device Restart | Forces a restart of the device after 60 seconds. Signed-in users lose unsaved work. |
| Client Repair | Starts `ccmrepair.exe`. The client is not available during the repair. |

### Client Actions in the light theme

![The Client Actions page in the light theme](../images/client-actions-light.png)

## Options and settings of this page

The history columns are **Started (UTC)**, **Action**, **Mode**, **Outcome**, **Account** and **Summary**.

## Limits

- Policy Reset is refused during a task sequence, client setup or an installation.
- SMS Agent Host Restart, Device Restart and Client Repair are refused only while a client setup, client repair or task sequence process or Windows Installer runs. A stuck state that the client reports gives a warning in the steps.
- The history holds only the runs that the action log of this computer holds.
- A schedule that the client does not have changes nothing, and the result says so.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| No user is signed in to the device. A user policy action needs a signed-in user. | No user session exists. | Run the action after a user signs in. |
| The action log could not be read. The log file has the reason. | The action log is not readable. | Check the file. See [Files and logs](../reference/files-and-logs.md). |

## Links

- [How to manage clients in Configuration Manager](https://learn.microsoft.com/intune/configmgr/core/clients/manage/manage-clients): Describes the client actions.
- [Send Schedule Tool](https://learn.microsoft.com/intune/configmgr/core/support/send-schedule-tool): Describes how to start the client schedules.
