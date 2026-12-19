# Action Catalog page

The Action Catalog page lists the actions that the tool can run, from the built-in catalog and from installed action packs. It shows the parameters of the selected action and runs it after a confirmation.

## What it does

**List Actions** reads the catalog for the inspected device. Each row shows the category, the action, the source, where it runs (**This computer** or **The device**), the confirmation tier and, when the action is not available, the reason. The filter box keeps the rows whose category, name or tooltip holds the text.

When you select an action, the parameter area on the left shows one entry control for each parameter: a text box, a list, a check box or a box for several lines. **Run Action...** checks the values and opens the confirmation. The description and the output of the action show in the box on the right.

An action pack is a folder with actions that an organization adds. **Check Pack Folder...** reads a pack folder and shows whether it passed, who trusts it and how many actions it has. It runs nothing. **Install Pack...** copies the pack to this computer after a confirmation.

![The Action Catalog page](../images/catalog-page.png)

## When to use it

Use it to run an action that has no page of its own, or an action of your organization.

## Requirements

- For **Run Action...**: an inspection of the device and **Enable Actions** on.
- For **Install Pack...**: **Enable Actions** on.
- For **Install Pack...**: the machine policy turns packs on and allows the publisher of the pack or the hash of its inventory file. A pack that has no signature runs only when the policy allows its hash. An administrator sets the policy before the install.

## Steps

### Run an action

1. Inspect the device. Select **Action Catalog** in the sidebar.
2. Select **List Actions**. The summary line gives the number of actions.
3. Select an action. Fill its parameters.
4. Turn on **Enable Actions**, then select **Run Action...**, or right-click and pick **Run Action...**.
5. View the confirmation. Select **Run**, **Dry Run** or **Cancel**.

An action that is not available has the reason in **Unavailable Because**, and its **Run** entries are off.

![An action selected in the catalog. This action has no parameters, so the parameter area is empty](../images/catalog-parameters.png)

### Check and install a pack

1. Select **Check Pack Folder...** and pick the folder. The output box shows the pack name, the folder, **Passed**, **Trusted by** and the number of actions, and the problems that the check found.
2. To install the pack, select **Install Pack...**, pick the folder and confirm. The confirmation names the folder and says that the actions then run from the catalog.

### Action Catalog page in the light theme

![The Action Catalog page in the light theme](../images/catalog-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Filter box | Empty | The text that a category, a name or a tooltip holds. |

## Limits

- The list depends on the device. A new inspection clears it.
- A value that is not valid for a parameter stops the run with the reason in the summary line.
- The page runs an action of a pack only when the pack passed the trust check.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The actions were not listed. | The catalog could not be read. The log file has the reason. | View the log file. |
| Action catalog: select an action. | **Run Action...** ran with no row. | Select a row. |
| Action catalog: inspect a device first. | The run needs a device. | Inspect a device. |
| The pack folder was not checked. | The folder could not be read. | Check the folder. |

## Links

- [about_Signing](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_signing): Describes script signing.
