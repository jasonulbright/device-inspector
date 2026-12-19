# Health page

The Health page shows the report of the last client health evaluation, the installed client components and checks that the tool runs now. It repairs nothing.

## What it does

**Read Health** reads two parts from the device over WinRM. The first part is the report that the last client health evaluation wrote, with the installed client components. The page does not start an evaluation. The second part is a set of checks that the tool runs. They check the client service and the services that the client needs. They also check the client WMI provider, the client health evaluation task and its last run, and the free space of the system drive.

![The Health page of CLIENT01](../images/health-page.png)

## When to use it

Use it when the site shows a device with failed client checks, or when the client does not behave as expected.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md). The page needs no SMS Provider.

## Steps

1. Inspect the device.
2. Select **Health** in the sidebar.
3. Select **Read Health**.
4. Review the summary line. It shows the result of the report, the time of the last evaluation and the result of the checks.
5. Select **Evaluation Report**, **Client Checks** or **Components** in the box.

In **Evaluation Report**, right-click a row and select **Open CcmEval Log** to open that log. It shows on the [Logs panel](logs.md). The right-click menu of each of the three lists has **Copy Row as JSON**.

### Health in the light theme

![The Health page in the light theme](../images/health-light.png)

## Options and settings of this page

| List | Columns |
|---|---|
| Evaluation Report | **Status**, **Check**, **Result Type**, **Result Code**, **Detail** |
| Client Checks | **Status** (Passed, Failed or Unknown), **Check**, **Detail** |
| Components | **Component**, **Display Name**, **Version**, **Enabled** |

## Limits

- Unknown in **Client Checks** means that the tool did not read the value, so the check gives no result.
- **Enabled** is empty when the component has no client setting, or when its settings do not agree.
- When the client only reports problems and does not repair them, the summary line says so.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The client health was not read. Check that the device is on and that WinRM is on. The log file has the reason. | The device did not answer. | Check the name, the network and WinRM. |

## Links

- [Client health checks](https://learn.microsoft.com/intune/configmgr/core/clients/manage/client-health-checks): Describes the checks and remediations of the client.
- [How to monitor clients](https://learn.microsoft.com/intune/configmgr/core/clients/manage/monitor-clients): Explains client status and client check.
