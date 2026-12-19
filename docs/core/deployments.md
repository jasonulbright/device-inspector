# Deployments page

The Deployments page lists the application, package and task sequence deployments of the client on the inspected device, and details of the installed software. With **Enable Actions** on, it installs, uninstalls, repairs and cancels applications and runs programs again.

## What it does

Select **Applications**, **Packages and Programs** or **Installed Software Details**, then select **List Deployments**. The box below the list shows the details of the selected row.

| Kind | Columns |
|---|---|
| Applications | **Application**, **Version**, **Resolved State**, **Install State**, **Device Target**, **Deadline (UTC)** |
| Packages and Programs | **Name**, **Package ID**, **Program ID**, **Last Status**, **Last Run (UTC)**, **Required** |
| Installed Software Details | **Name**, **View**, **Size**, **Install Location**, **Install Source** |

![The Deployments page of CLIENT01](../images/deployments-page.png)

## When to use it

Use it to find why a deployment did not run, or to start it again on one device.

## Requirements

- An inspection of the device, and the Configuration Manager client on the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md). The page needs no SMS Provider.

## Steps

### List the deployments

1. Inspect the device.
2. Select **Deployments** in the sidebar.
3. Select the kind, then select **List Deployments**.
4. Narrow the list with the filter box (name or ID), **User Experience Only** (applications), **Not Installed Only** (applications and programs) or **Hide Task Sequences** (programs).

### Install, uninstall, repair or cancel an application

1. Turn on **Enable Actions**.
2. Select one or more application rows, then right-click.
3. Select **Install...**, **Uninstall...**, **Repair...** or **Cancel Pending...**.
4. Select **Dry Run** or **Run**. The device can restart, as the deployment sets.

An entry is off when the client does not allow the action, or when the application targets a user. The tooltip gives the reason. The run waits for the outcome, at most 10 minutes.

### Run a program or task sequence again

1. Turn on **Enable Actions**.
2. Right-click one program row, then select **Run Again...**.
3. Select **Dry Run** or **Run**. The program can change the device and restart it.

For a required deployment, the tool sets the local policy to run the program again, starts the deployment and puts the old values back. During the run, the tool keeps the old values and a restore task on the device.

### Edit a policy value

1. Turn on **Enable Actions**.
2. Right-click a program row, then select **Edit Policy Value...**.
3. In the **Edit Policy Value** dialog, select the property: `ADV_MandatoryAssignments`, `ADV_RepeatRunBehavior`, `ADV_RetryCount` or `ADV_RetryInterval`. Enter the value, then select **Continue**.
4. Select **Dry Run** or **Run**.

The value is in the local policy of the device only. The next machine policy from the site replaces it.

### Start an application evaluation

With **Enable Actions** on, select **Machine Policy Evaluation...**, **User Policy Evaluation...** or **Global Evaluation...**. A required deployment can start. These buttons start the application manager actions. They are not the client actions with similar names.

### Open a client log

Right-click a row, select **Open Log**, then select the log. Application rows offer `AppEnforce.log`, `AppDiscovery.log`, `AppIntentEval.log`, `CAS.log`, `ContentTransferManager.log` and `DataTransferService.log`. Program rows offer `execmgr.log`, `smsts.log` and `TSManager.log`.

### Deployments in the light theme

![The Deployments page in the light theme](../images/deployments-light.png)

## Options and settings of this page

| Control | Effect |
|---|---|
| **Hide Task Sequences** | Hides task sequence rows. The tool saves the choice. |

## Limits

- The tool acts on device-targeted applications only.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The deployments were not listed. Check that the device is on, that WinRM is on and that the client is installed. The log file has the reason. | The device did not answer, or it has no client. | Check the name, WinRM and the client. |
| This row has no package ID and program ID. | The tool cannot run the row again. | Pick a row with both IDs. |

## Links

- [CCM_Application client WMI class](https://learn.microsoft.com/intune/configmgr/develop/reference/core/clients/sdk/ccm_application-client-wmi-class): Lists the methods and evaluation states of an application on the client.
- [ExecutePrograms method in class CCM_ProgramsManager](https://learn.microsoft.com/intune/configmgr/develop/reference/core/clients/sdk/executeprograms-method-in-class-ccm_programsmanager): Describes the ExecutePrograms method.
