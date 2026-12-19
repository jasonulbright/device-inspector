# Device Details page

The Device Details page shows hardware, client events, client agent settings, power settings and collection variables of the inspected device, one part at a time.

## What it does

Select a part in the box, then select **Read Details**.

| Part | Content |
|---|---|
| **Hardware** | Computer, BIOS, volumes, physical disks, BitLocker state and network adapters. The tool reads no BitLocker key and no recovery password. |
| **Client Events** | Events about the client from the Application and System event logs of the last 7 days, at most 100. |
| **Client Agent Settings** | Assigned site code, automatic site assignment, ports, DNS suffix, management points, server locator point, client ID and the client folders. |
| **Power Settings** | The settings of the active power plan, on power and on battery. |
| **Collection Variables** | The collection variables of the device. When the inspection read the site, the tool also reads the values there. It shows no value of a hidden variable, or of a variable whose name looks like a secret. |

![The Device Details page of CLIENT01](../images/device-details-page.png)

## When to use it

Use it to check one part of a device without a remote desktop session.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md).

## Steps

### View a part

1. Inspect the device.
2. Select **Device Details** in the sidebar.
3. Select the part, then select **Read Details**.

### Change a client agent setting

1. Turn on **Enable Actions**.
2. In **Client Agent Settings**, right-click a row, then select **Change Value...**.
3. In the **Change Agent Setting** dialog, enter the new value. For automatic site assignment, enter True or False. Select **Restart SMS Agent Host** when the client must restart. With this selection, the tool changes nothing while a client setup, client repair or task sequence process or Windows Installer runs.
4. Select **Continue**.
5. Select **Dry Run** or **Run**.

The tool changes the assigned site code, automatic site assignment, the HTTP and HTTPS ports, the DNS suffix, the server locator point and the client cache folder. It changes no other setting.

**Open Folder** opens a client folder of the device in File Explorer. **Copy Value** copies the value. The other lists have **Copy Row as JSON**.

### Device Details in the light theme

![The Device Details page in the light theme](../images/device-details-light.png)

## Options and settings of this page

None.

## Limits

- The site can write its own port settings back to a client that reads them from Active Directory or a management point.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The details were not read. Check that the device is on and that WinRM is on. The log file has the reason. | The device did not answer. | Check the name, the network and WinRM. |

## Links

- [About client settings](https://learn.microsoft.com/intune/configmgr/core/clients/deploy/about-client-settings): Describes the settings that the site sends to the client.
