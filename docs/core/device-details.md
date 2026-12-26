# Device Details page

The Device Details page shows hardware, client events, client agent settings, power settings, collection variables and discovery data of the inspected device, one part at a time. It also saves the Group Policy result of the device.

## What it does

Select a part in the box, then select **Read Details**.

| Part | Content |
|---|---|
| **Hardware** | Computer, BIOS, volumes, physical disks, BitLocker state and network adapters. The tool reads no BitLocker key and no recovery password. |
| **Client Events** | Events about the client from the Application and System event logs of the last 7 days, at most 100. |
| **Client Agent Settings** | Assigned site code, automatic site assignment, ports, DNS suffix, management points, server locator point, client ID and the client folders. |
| **Power Settings** | The settings of the active power plan, on power and on battery. |
| **Collection Variables** | The collection variables of the device. When the inspection read the site, the tool also reads the values there. It shows no value of a hidden variable, or of a variable whose name looks like a secret. |
| **Discovery Data** | The values of the resource record of the device on the site. This part reads the site with `Get-CMDevice`, so it needs an inspection with an SMS Provider. |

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

### Save the Group Policy result

1. Inspect the device. Select **Device Details** in the sidebar.
2. Select **Group Policy Result...**.
3. In the **Group Policy Result** dialog, enter a user as `DOMAIN\name`, or leave the box empty for the computer part only.
4. In the Save As dialog, select the folder and the file name.

The tool runs `gpresult.exe` on the device over WinRM, reads the HTML report and removes the temporary file on the device. It refreshes and changes no policy. A user part exists only for a user who has signed in on the device.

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
| Device details: the discovery data needs an inspection with an SMS Provider. | The inspection read no site. | Set the SMS Provider in **Options**, then inspect again. |
| Group Policy result: check that the device is on and that WinRM is on. | The read failed. | Check the name, the network and WinRM. |
| The device made no Group Policy report. The log file has the reason. | `gpresult.exe` gave no report. | Review the log file. For a user report, the user must have signed in on the device. |

## Links

- [About client settings](https://learn.microsoft.com/intune/configmgr/core/clients/deploy/about-client-settings): Describes the settings that the site sends to the client.
