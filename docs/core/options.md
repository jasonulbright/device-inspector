# Options dialog

The Options dialog sets the connection, the theme, the script trust, the client reinstall values and the update check, and shows the version and the requirements of the tool.

## What it does

The dialog has six sections. **Connection** holds the SMS Provider, the site code, **Clear Site**, **Show Ping Button** and **Run Setup**. **Appearance** holds **Theme** (System, Dark, Light). **Scripts** holds **Allow Unsigned Scripts**, **Trust Any Signer** and the **Signer Thumbprint**. **Client Reinstall** holds the ccmsetup switches and client.msi properties of a client installation. **Updates** holds the automatic update check. **About** shows the version, the build date, the license, the components, the requirements and links to the project pages.

## When to use it

Use it to set the SMS Provider once, or to set a site code.

## Requirements

None. The dialog does not connect to the site.

## Steps

### Set the connection

1. Select **Options** in the sidebar.
2. Select **Connection**.
3. In **SMS Provider (FQDN)**, enter a computer name or an FQDN. The empty box shows the hint `For example sms01.example.com`.
4. In **Site Code**, enter the three letters or digits of the site code, for example `XYZ`. The empty box shows the hint `For example XYZ. Required.` The site code is required when an SMS Provider is set. When the suite launcher chose a site, the box is read-only. See [Sites](#sites).
5. Select **OK**. The tool saves the two values and copies the SMS Provider to the SMS Provider box of the Inspect bar. Select **Cancel** or press Esc to discard the change.

![The Connection section of the Options dialog](../images/options-connection.png)

**OK** checks the two values first. When a value is wrong, a message box with the title **Device Inspector** opens, and the dialog stays open. The message box has a title that differs from the dialog title, so that you do not mix up the two windows. The message box shows one line for each wrong value:

- A site code of another form.
- An SMS Provider with no site code.
- A site code with no SMS Provider.
- An SMS Provider that holds a character other than letters, digits, dots, hyphens and underscores.

Select **OK** in the message box, correct the value, and select **OK** in the dialog again.

![The message for an SMS Provider with no site code](../images/options-needs-site-code.png)

![The message for a wrong site code](../images/options-bad-site-code.png)

### Sites

The AppPackager Suite launcher chooses the site. When a site is chosen, **Site Code** is read-only. The tooltip says: Change the site in the AppPackager Suite launcher, then restart this tool. **SMS Provider (FQDN)** stays editable and is saved with the site.

The tool keeps its site data per site in `%LOCALAPPDATA%\AppPackagerData\sites\<SITE>\tools\device-inspector`, for example `sites\AB1\tools\device-inspector`. The site data are the site settings (`prefs.json`: the SMS Provider, the site code and the last device), the action log `DeviceInspector-actions.log` and the `reports` folder. A site such as `CD2` has its own folder and shows none of the data of `AB1`.

A tool that is open keeps its site until you restart it. When the launcher chooses another site, the footer shows a note, for example: The launcher now uses site CD2. This window keeps site AB1 until you restart it.

The first start after an update copies the old data of the site into the site folder. The tool keeps the old files. The log shows `Site AB1; data in <folder>` at each start. When no site is chosen, the tool uses its old places beside the script.

![The Site Code field and its tooltip](../images/options-site.png)

![The footer note after the launcher chose another site](../images/footer-site-note.png)

### Set the theme

1. Select **Appearance**.
2. Pick **System**, **Dark** or **Light** in **Theme**. **System** follows the app theme of Windows. The switch at the bottom of the sidebar picks **Dark** or **Light** and replaces **System**.
3. Select **OK**.

![The Appearance section of the Options dialog](../images/options-appearance.png)

### Set the script trust

1. Select **Scripts**.
2. Select **Allow Unsigned Scripts** to run a script that has no signature. Select **Trust Any Signer** to run a signed script when this computer trusts its signer.
3. To trust one signer only, clear **Trust Any Signer** and the **Trust Any Valid Signer** check box of the Scripts page. Then enter the 40 hexadecimal characters of its certificate thumbprint in **Signer Thumbprint**, or pick one of the code signing certificates of this computer in the list. **Clear Thumbprint** empties the box.
4. The text under the list shows the saved settings. It does not change while you edit. Select **OK**, then open Options again to see the new text.
5. Select **OK**.

The [Scripts page](scripts.md) uses these settings. Its own check boxes work for the current start only.

![The Scripts section of the Options dialog](../images/options-scripts.png)

### Set the client reinstall values

1. Select **Client Reinstall**.
2. Select **Use PKI Certificate** to add the /UsePKICert switch, or **Skip the CRL Check** to add the /NoCRLCheck switch.
3. Enter a value in **Management Point** (/mp), **Source Folder** (/source) or **Site Code (SMSSITECODE)** to replace the value of the device.
4. In **Further Switches and Properties**, enter other ccmsetup switches and client.msi properties on one line, for example `/logon FSP=fsp01.example.com`. A switch starts with `/`. A property is `NAME=value`.
5. Select **OK**.

An empty box or a clear check box keeps what the device already uses. The command line puts all ccmsetup switches before the client.msi properties. A further switch or property replaces the value of the same name. The tool refuses `/uninstall`, and it refuses a registration token, a password or another secret.

![The Client Reinstall section of the Options dialog](../images/options-reinstall.png)

The functions `Invoke-DeviceInspectorClientInstall` and `Get-DeviceInspectorClientInstallCommand` and the shipped script **Reinstall the client** take these values. See [Module functions](../reference/module-functions.md).

### Set the update check

These settings apply to a copy that is not part of a suite install. A suite install checks for updates through the suite.

1. Select **Updates**.
2. Select **Check for Update at Start**, or clear it.
3. In **Check Interval in Hours**, enter a whole number from 1 to 720.
4. Select **OK**.

**Last Check** shows the local time of the last check, or "No check yet.". The check sends no device data. See [Program Update](program-update.md).

### View the version

1. Select **About**.
2. View the version, for example `Device Inspector v2026.11.07.0004`. The section also shows the build date, the license text, the components, the runtime and the requirements.

![The About section](../images/options-about.png)

### Options in the light theme

![The Options dialog in the light theme](../images/options-light.png)

## Options and settings of this page

| Control | Default | Effect |
|---|---|---|
| **SMS Provider (FQDN)** | Empty, or the value that the suite launcher hands over | The SMS Provider computer. The footer and the read-only SMS Provider box on the Inspect bar show this value, for example `Site MCM`, a middle dot, and `cm01.contoso.com`. |
| **Site Code** | Empty, or the value that the suite launcher hands over | A three-character site code. Required with an SMS Provider. The tool no longer asks the provider for it. Read-only when the launcher chose a site. |
| **Check for Update at Start** | On | A copy outside a suite install looks for a newer release at start, when the interval passed. |
| **Check Interval in Hours** | 24 | The hours between two checks at start, 1 to 720. |

The text under the boxes says that the tool connects with the Windows account that runs it, that you can enter alternate credentials with **Alternate Credentials** in the window, that the tool holds them in memory only and stores no password, that the tool needs the Configuration Manager console on this computer, that the account needs local administrator rights on the device (WinRM), and that a domain admin account that is a local administrator of the SMS Provider computer needs no Configuration Manager role, that an account with fewer rights on the site is not tested, and that only actions make changes. The rights statement was tested on the lab only. For another account, check the Configuration Manager roles and scopes in your site. An account with other rights is not tested.

## Limits

- The dialog has no credential field. To use another account, select **Alternate Credentials** in the window. See [Alternate credentials](window.md#use-alternate-credentials).
- A site code needs an SMS Provider. See [Inspect bar](inspect.md).

## Troubleshooting

Each message opens in a message box with the title **Device Inspector**.

| Message | Cause | Fix |
|---|---|---|
| The site code is three letters or digits. | The site code has another form. | Enter three letters or digits. |
| Check Interval in Hours: enter a whole number from 1 to 720. | The interval has another form. | Enter a whole number from 1 to 720. |
| An SMS Provider needs a site code. Enter it in Options. | The SMS Provider is set and the site code is empty. | Enter the site code. |
| A site code needs an SMS Provider. | The site code is set and the SMS Provider is empty. | Enter the SMS Provider, or clear the site code. |
| Enter the SMS Provider as a computer name or an FQDN. | The SMS Provider holds another character. | Enter a computer name or an FQDN. |

## Links

- [Plan for the SMS Provider](https://learn.microsoft.com/intune/configmgr/core/plan-design/hierarchy/plan-for-the-sms-provider): Explains what the SMS Provider is.
