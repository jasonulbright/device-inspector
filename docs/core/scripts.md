# Scripts page

The Scripts page lists the PowerShell scripts of the library, lets you write and save your own, and runs a script on the inspected device or on a list of devices. A run changes devices, so it needs **Enable Actions** and a confirmation.

## What it does

The **Show** box has three parts:

- **Script Library** lists the scripts of three folders: the shipped scripts, your folder (`%APPDATA%\DeviceInspector\Scripts`) and the folder of your organization (`%ProgramData%\DeviceInspector\Scripts`). The shipped scripts sit in the groups **GET** (read a value), **DO** (start an action) and **FIX** (correct a fault). The grid shows the folder, the name, the library, the signature, whether the script changes the device, whether it is disruptive, and the description. The text of the selected script shows below the grid.
- **Editor and Saved Scripts** holds a text box for your own script and the list of saved scripts. **Save**, **Duplicate**, **Delete...** and **Export...** manage them. The saved scripts are files on this computer.
- **Results** shows one row for each device of the last run, with the status, the seconds and the detail. The output of the selected device shows below the grid.

The page runs a script only after a signature check. A shipped script runs without a signature. An organization script runs without a signature only when it is in the folder that only administrators can change, **Allow Unsigned Scripts** is on, and the run is on one device. A script of your folder or of the editor needs **Allow Unsigned Scripts**, or a signature that **Trust Any Valid Signer** or the signer thumbprint accepts. See [Options dialog](options.md) for the trust settings.

![The Scripts page with the script library](../images/scripts-page.png)

## When to use it

Use it to run a read or a fix on one device or on a list of devices, with a confirmation that names the devices.

## Requirements

- For **Run on Inspected Device...**: an inspection of the device.
- For **Run on Listed Devices (N)...**: a list of device names in the box.
- **Enable Actions** is on.
- WinRM to each device, and an account with the rights in [Permissions](../reference/permissions.md).

## Steps

### List and read a script

1. Select **Scripts** in the sidebar.
2. Select **List Scripts**. The summary line gives the number of scripts.
3. Type text in the filter box to keep the scripts whose folder, name or description holds it.
4. Select a script to read its text. A script that the page cannot run shows the reason in the summary line.

### Run a script on the inspected device

1. Turn on **Enable Actions**.
2. Select a script, then select **Run on Inspected Device...**.
3. The confirmation names the script and the device. Select **Run**, **Dry Run** or **Cancel**. A dry run lists the targets and connects to no device.
4. The **Results** part opens with the result.

### Run a script on a list of devices

1. Enter the device names in the box, separated by commas, or select devices on the Device List page and select **Add Device List Selection**.
2. The button shows the number of devices: **Run on Listed Devices (N)...**.
3. Select the button. The confirmation shows a banner with the number of devices and their names.
4. Select **Run**, **Dry Run** or **Cancel**.

![The confirmation of a run on two devices, with the device count in the banner](../images/scripts-confirm-list.png)

A run takes at most 50 devices. A list of more devices is refused with the limit in the message.

### Scripts with parameters

A script with no mandatory parameter runs with no value. The shipped script that reinstalls the client has parameters: the management point and the site code. The page fills them as follows:

- For one device, a value that you typed in the **Client Setup** boxes of the [Maintenance page](maintenance.md) replaces the saved **Client Reinstall** value of [Options](options.md). A value that the Maintenance page read from the inspected device can also fill them.
- For a list of devices, the page takes the two values only from what you typed in those boxes, or else from **Client Reinstall** in Options. A value that the page read from the inspected device never goes to the other devices.
- The confirmation shows both values and the number of devices, for example "The run uses these two values on all 2 devices.".
- A script with another mandatory parameter is not runnable from the page. It has no **Run** entry, and the summary line gives the reason. Run it in a PowerShell console on the device.

### Write and save a script

1. Pick **Editor and Saved Scripts**. Write the script in the box.
2. Enter a name, then select **Save**. Select a saved script to load it. **Duplicate** copies it. **Export...** saves it as a `.ps1` file. **Delete...** asks for a confirmation.
3. Select **Run on Inspected Device...** to run the text of the box. The run uses the name of the box, or "Editor script".

![The Editor and Saved Scripts part](../images/scripts-editor.png)

### Scripts page in the light theme

![The Scripts page in the light theme](../images/scripts-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Allow Unsigned Scripts | Off at each start | Lets an unsigned script run on one device. |
| Trust Any Valid Signer | Off at each start | Accepts each script whose signature this computer trusts. |
| Devices box | Empty | The devices of **Run on Listed Devices (N)...**. |

The trust settings of [Options](options.md) apply too.

## Limits

- A script that can restart the device, sign out users or delete data is disruptive. The run needs the confirmation.
- A run on more than one device needs a signed script. Only a shipped script is free of this rule.
- The action log holds the name, the hash and the status of each device. It holds no script text, no value and no output.
- A run takes at most 50 devices. The list box takes at most 200 names.
- The page refuses a script file larger than 4 MB.
- The output of a device is cut at 1 MB. Text that looks like a secret is replaced with `***`.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| Scripts: select a script. | A run ran with no script. | Select a script. |
| Scripts: inspect a device first. | **Run on Inspected Device...** needs an inspection. | Inspect a device. |
| Scripts: the list has N devices. The limit is 200. Shorten the list. | The list box is too long. | Shorten the list. |
| This computer does not trust the signer. | The signature is not trusted here. | Trust the signer in Windows, or use a script with a signature that this computer trusts. **Allow Unsigned Scripts** does not help here. |
| The Scripts page cannot run "`<script>`". The script needs a value for `<name>`, and the page has no field for it. | A mandatory parameter has no field. | Run the script in a console on the device. |
| The script "`<script>`" needs `<value>`. Enter the Client Reinstall values in Options, or the management point and the site code in the Setup part of the Maintenance page. Nothing ran. | The reinstall script has no management point or site code. | Enter the values. |

## Links

- [about_Signing](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_signing): Describes script signing.
- [Get-AuthenticodeSignature](https://learn.microsoft.com/powershell/module/microsoft.powershell.security/get-authenticodesignature): Describes the signature check that the page uses.
