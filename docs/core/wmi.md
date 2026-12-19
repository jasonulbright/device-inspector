# WMI Browser page

The WMI Browser page lists the WMI classes and instances of one namespace on the inspected device. It also runs a short list of named queries. It only reads.

## What it does

- **Namespace** is a fixed list of the namespaces of the client and of Windows: `root\cimv2`, `root\ccm` and the client namespaces below it, `root\cimv2\sms` and `root\wmi`.
- **List Classes** reads the class names of the namespace. The filter box keeps the names that hold the text.
- **List Instances** reads the instances of the selected class. The number box (50, 500 or 5000) is the most instances that the page reads. When more exist, the summary line says so.
- The **Properties** grid shows the name, the type and the value of each property of the selected instance.
- **Query** is a list of named queries of one value, for example **Operating System**, **LastHWInv**, **FreeDiskSpace on C:** and **BIOS Version**. **Run Query** shows the text of the answer.

![The WMI Browser page with the instances of Win32_OperatingSystem](../images/wmi-page.png)

## When to use it

Use it to look at a WMI class of the client when no page shows it, and to check one value, for example the last hardware inventory time.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md).

## Steps

### View a class

1. Select **WMI Browser** in the sidebar.
2. Pick a namespace, then select **List Classes**.
3. Type part of a class name in the filter box, then select the class.
4. Pick the number of instances, then select **List Instances**.
5. Select an instance. Its properties show below the lists.

### Copy an instance

Right-click an instance. **Copy Path** copies the WMI path. **Copy Query Command** copies a PowerShell command that reads the instance. **Copy Row as JSON** copies the rows as JSON text. **Read Instance Again** reads the selected instance from the device again. A class whose keys give no safe command shows a line in the window log.

### Run a named query

1. Pick a query in the **Query** box, then select **Run Query**.
2. The text of the answer replaces the properties grid. Select an instance to see its properties again.

![The answer of a named query](../images/wmi-query.png)

### WMI Browser page in the light theme

![The WMI Browser page in the light theme](../images/wmi-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Namespace box | The first namespace | The namespace that **List Classes** reads. A change clears the lists. |
| Filter classes box | Empty | The text that a class name holds. |
| Number box | 50 | The most instances that **List Instances** reads. |

## Limits

- The page only reads. It has no method call and no write.
- The namespace list is fixed.
- A new inspection of another device clears the lists.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The classes were not listed. | The device did not answer over WinRM. The log file has the reason. | Check the name, the network and WinRM. |
| WMI: list the classes, then select one. | **List Instances** ran with no class. | Select a class. |
| There are more instances. Select a larger number. | The class has more instances than the number box. | Pick 500 or 5000. |

## Links

- [WMI classes of the client](https://learn.microsoft.com/intune/configmgr/develop/reference/core/clients/client-classes/client-wmi-classes): Lists the classes of the Configuration Manager client.
