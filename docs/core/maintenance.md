# Maintenance page

The Maintenance page repairs and maintains the Configuration Manager client of the inspected device. It has four parts. Most buttons change the device, so they need **Enable Actions**.

## What it does

The **Show** box picks the part:

- **Maintenance Actions** lists client actions that the Client Actions page does not hold: schedule cycles such as the client authentication cycle and the location service refresh, state resets such as the reset of paused software distribution, and session actions such as sign out of all users and the shut down of the device. The **Effect** column and the detail box tell what each action does. **Run...** opens the confirmation. The confirmation repeats the warning of the action.
- **Repairs** lists six repairs of the WMI repository, the client namespace, the common libraries, the message queue and the client certificates. **Check WMI Repository** reads the state of the WMI repository and changes nothing.
- **Client Setup** installs, reinstalls or removes the client. **Read Setup Values** reads the management point, the site code, the client version, the cache size, the PKI state and the state of the setup from the device.
- **DCOM Permissions** reads the DCOM permissions that the client needs. **Reset Permission...** sets one of them to the Windows default.

![The Maintenance page, part Maintenance Actions](../images/maintenance-page.png)

## When to use it

Use it when a client does not work and the Client Actions page did not help: a broken WMI repository, a client with wrong certificates, or a client that must be installed again.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md).
- **Enable Actions** is on for every button with three dots. See [Actions](actions.md).

## Steps

### Run a maintenance action or a repair

1. Select **Maintenance** in the sidebar and pick **Maintenance Actions** or **Repairs**.
2. Select a row. View the effect in the detail box.
3. Select **Run...**, or right-click and pick **Run...**. The confirmation names the action and its effect. Select **Run**, **Dry Run** or **Cancel**.
4. In **Maintenance Actions**, for a row with a client log, right-click and pick **Open Log**. The Logs page then shows that file.

A repair refuses to run during a task sequence, a client setup or an installation.

![The Repairs part of the Maintenance page](../images/maintenance-repairs.png)

### Install or reinstall the client

1. Pick **Client Setup**, then select **Read Setup Values** to see what the device has now.
2. The two boxes hold the management point and the site code. The values of **Client Reinstall** in [Options](options.md) fill them first. A value that you type replaces the saved one. A value that the read took from the device fills an empty box.
3. To clear the client cache items that are not in use first, select **Clear Cache First**.
4. Select **Install Client...**. The confirmation shows the command line of ccmsetup with the values that it uses. Select **Run**, **Dry Run** or **Cancel**.
5. To remove the client, select **Remove Client...**. The confirmation says that the device is not managed until a client is installed again.
6. To run your own install script, select **Load Install Script**, read the text in the box, then select **Run Install Script...**. The confirmation gives the number of lines. The script runs on the device with the account that the confirmation names.

For an installation, the device downloads `ccmsetup.exe` from the management point over HTTPS first, and over HTTP only when HTTPS fails. When both fail, it uses the copy on the device. The file runs only when its signature is valid, the signer is Microsoft Corporation, and its name, product and version are those of the Configuration Manager setup.

![The Client Setup part with the confirmation of Install Client](../images/maintenance-setup-confirm.png)

### Read and reset DCOM permissions

1. Pick **DCOM Permissions**, then select **Read Permissions**. The grid shows each permission with its SDDL. An empty SDDL means the Windows default.
2. Select a row, then select **Reset Permission...**. The confirmation names the permission. After a run, the page reads the permissions again.

![The DCOM Permissions part of the Maintenance page](../images/maintenance-dcom.png)

### Maintenance page in the light theme

![The Maintenance page in the light theme](../images/maintenance-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Show box | Maintenance Actions | The part of the page. |
| Management point and site code boxes | The Client Reinstall values of Options | The values of an install. |
| Clear Cache First | Off | Deletes the cache items that are not in use before the install. |

The switches and properties of the install come from **Client Reinstall** in [Options](options.md).

## Limits

- The install and the remove change the device at once. Use **Dry Run** first.
- The client stops during a setup.
- A value of the Setup boxes that came from the inspected device is never passed to other devices. See [Scripts page](scripts.md).
- A new inspection of another device clears the page.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| Maintenance: select an action. | **Run...** ran with no row. | Select a row. |
| Client setup: the management point is not a host name. | The box has characters that a host name does not have. | Enter a host name. |
| Client setup: a site code has three letters or digits. | The site code has another form. | Enter the three-character site code. |
| Client setup: a Client Reinstall value in Options is not valid. Nothing changed. | A value in **Client Reinstall** gives no valid command line. | Correct the value in **Options**. |
| The WMI repository was not checked. | The device did not answer. The log file has the reason. | Check WinRM. |

## Links

- [How to install clients](https://learn.microsoft.com/intune/configmgr/core/clients/deploy/deploy-clients-to-windows-computers): Describes the ccmsetup switches and client.msi properties.
- [About client installation properties](https://learn.microsoft.com/intune/configmgr/core/clients/deploy/about-client-installation-properties): Lists the properties of the client install.
