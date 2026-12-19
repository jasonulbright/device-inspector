# Baselines page

The Baselines page lists the configuration baselines (the window also calls them compliance baselines) of the client on the inspected device, with the configuration items of each one. With **Enable Actions** on, it evaluates baselines.

## What it does

**List Baselines** reads the baselines of the client over WinRM. The upper list shows **Display Name**, **Version**, **Compliance**, **Device Target**, **Last Evaluation (UTC)** and **Status**. The lower list shows the configuration items of the selected baseline: **Configuration Item**, **Type**, **Version**, **Compliance**, **Severity** and **Broken Rules**. The items come from the report of the last evaluation that the client stores.

![The Baselines page of CLIENT01](../images/baselines-page.png)

## When to use it

Use it to find which rule makes a device non-compliant.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md). The page needs no SMS Provider.

## Steps

### List the baselines

1. Inspect the device.
2. Select **Baselines** in the sidebar.
3. Select **List Baselines**.
4. Select a baseline to view its configuration items. Type in the filter box to filter by name.

### Evaluate baselines

1. Turn on **Enable Actions**.
2. Select one or more baselines.
3. Select **Evaluate...**. You can also right-click and select **Evaluate...**.
4. Select **Dry Run** or **Run**. A baseline with remediation can change the device.

**Copy Row as JSON** in the right-click menu copies the selected baselines with their items.

### Baselines in the light theme

![The Baselines page in the light theme](../images/baselines-light.png)

## Options and settings of this page

None.

## Limits

- An evaluation that the tool starts can leave the remediation script of a deployment unrun.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The baselines were not listed. Check that the device is on and that WinRM is on. The log file has the reason. | The device did not answer. | Check the name, the network and WinRM. |

## Links

- [Monitor compliance settings](https://learn.microsoft.com/intune/configmgr/compliance/deploy-use/monitor-compliance-settings): Describes compliance results on the client and in the console.
- [How to deploy configuration baselines](https://learn.microsoft.com/intune/configmgr/compliance/deploy-use/deploy-configuration-baselines): Describes how the client evaluates a baseline.
