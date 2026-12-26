# Window, connection and home page

This page covers the parts of the window that do not belong to one device panel: the connection row, the alternate credentials, the home page, the page search, the first setup and the start arguments.

## What it does

The connection row tests the WinRM connection to a device and then inspects it. The home page holds the pages that you pinned. The page search opens a page by a part of its title. The tool uses the Windows account that runs it, or the account that you enter with **Alternate Credentials**. The window has no password box of its own.

## When to use it

Use it to change to another device, to use another account, to set the WinRM port or SSL, or to search for a page.

## Requirements

WinRM access to the device for **Connect**.

## Steps

### Connect to a device

1. Enter the device name in the **Device** box, or select it in **Recent Devices** (the last ten).
2. If the device uses another WinRM port or HTTPS, enter **WinRM Port** and select **Use SSL**. The tool saves the two values and uses them for each read and action.
3. Select **Connect**. The line below the row shows the authentication, the operating system, the client, the site and the pending restart. Then the tool inspects the device.

The window title names the device. A new connection clears the data of the device before it from each panel, and drops a late result of that device. **Disconnect** stops a running read and clears the panels. A device action that runs is not stopped. **Ping** shows only when **Show Ping Button** is on in **Options**.

### Use alternate credentials

1. Select **Alternate Credentials** in the connection row, or select the account text in the footer.
2. In the Windows credential dialog, enter the account and the password.

The tool uses this one account for the SMS Provider and for every device. The password stays in memory only. The tool does not save it, show it or write it to a log. The account is gone when you close the window.

The footer shows the account in use, for example `Account: CONTOSO\admin1 (Signed In)`. The text in parentheses is **Signed In**, **Alternate** or **Refused**. **Clear Alternate Credentials** shows next to it while alternate credentials apply. It removes them, closes the share sessions that they opened, and returns to the signed-in account. You cannot change or clear the credentials while a read or an action runs.

When Windows refuses the account on a computer, the tool makes no other attempt with it there until you set the credentials again. This prevents an account lockout. The log names the computer.

Special cases:

- When the SMS Provider is this computer, the tool uses the signed-in account for the site. It uses the alternate account for the devices.
- A tool that the window starts runs as the signed-in user. It uses the alternate account for network connections only, as `runas /netonly` does.
- The Intel AMT tools get no alternate account. File Explorer also starts as the signed-in user. For **Open Folder...**, the tool first opens a share session to the device with the alternate account.
- The action log and the confirmations name the account that performs the action. With alternate credentials, that is the alternate account. It is the signed-in account for a change of the site when the SMS Provider is this computer, for an update of the tool, for an action pack installation, for a local catalog action, for the report file or clipboard, for the Intel AMT tools, and for a tool or a folder of this computer. Resource Explorer and Status Message Viewer connect to the SMS Provider, so the SMS Provider decides for them. The Remote Control viewer connects to the device and to the SMS Provider. A remote console that `Open-DeviceInspectorRemoteConsole -UserName` opens records that user name.

### Pin a page to the home page

1. Open the page.
2. Select **Pin to Home**. Select **Home** in the sidebar to see the tiles. **Unpin** removes a tile.

![The home page with three pinned pages](../images/home-page.png)

![The home page in the light theme](../images/home-light.png)

### Use the page groups

The sidebar groups the pages under six headers: **Devices**, **Inventory**, **Software Distribution**, **Monitoring**, **Client Agent** and **Tools**. **Home** stands above them. The groups follow the trees of Client Center for Configuration Manager Clients and the pages of the client operations console.

1. Select a header, or press Enter or Space on it, to collapse or expand its group. Right expands the group of the focused header and Left collapses it.
2. A collapsed group still shows the page that is open, so the selected page is always in the list.
3. The tool saves which groups are collapsed. At the first start only **Devices** is open. When the saved list is missing or not valid, the first-start state applies.

With the default groups, every entry fits a 1920 by 1032 window with no scroll bar. With more groups open than fit, the list scrolls.

![The sidebar with the Devices group open and the other groups collapsed](../images/nav-groups.png)

### Find a page

Press Ctrl+F, enter a part of the page title, and press Enter. **Back** (Alt+Left) goes to the page that you came from. **Menu** (Ctrl+B) hides or shows the page list.

### First setup

The setup opens at the first start when no SMS Provider is set. It has the steps Welcome, Site and Review. **Skip** saves no site. **Finish** saves the site and tests no connection. **Run Setup** in **Options** opens it again.

![The first step of the setup](../images/setup-welcome.png)

![The Site step of the setup](../images/setup-site.png)

![The Review step of the setup](../images/setup-review.png)

### Start arguments

Give the arguments after the script name, for example `powershell -ExecutionPolicy Bypass -File start-deviceinspector.ps1 WS01`.

| Argument | Effect |
|---|---|
| `<device>` or `-ComputerName <device>` | Connects to the device at start. |
| `/RegisterConsole` or `-RegisterConsole` | Adds Device Inspector to the device menus of the Configuration Manager console, then closes. Run as administrator. |
| `/UnRegisterConsole` or `-UnRegisterConsole` | Removes that menu entry, then closes. |
| `-debug` | Connects to `127.0.0.1`. |
| `--no-elevate` | Accepted. It has no effect. |
| `/?`, `-?`, `-h` or `--help` | Shows the list of arguments, then closes. |

A device name holds letters, digits, dots, hyphens and underscores. An argument that is not known gives a warning with its position, and the tool does not connect. The warning does not repeat the text of the argument. No argument takes an account or a password.

## Labels

Buttons, headers, menu items, check boxes, field labels, group and row names, and window titles are in Title Case, for example **Client Logs** in the folder list and **Operating System (Device)** on the **Device** panel. Body text, messages and tooltips are in sentence case. A name that you create, such as a saved script or a folder that you add, keeps the spelling that you wrote. The settings keys and the page names that the settings save do not change, and a folder name of an older version still opens the folder.

## Limits

- A connection to an IP address fails with the signed-in account on most networks. The window shows a warning. Use the device name.
- The theme list has System, Dark and Light. It has no high contrast theme.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| Windows refused the account `<account>` on `<computer>`. ... | The user name or the password is wrong, or the account has no right there. | Check the account, then select **Alternate Credentials** and enter it again. |
| Alternate credentials: wait until the running work and the running actions end, then change the credentials. | A read or an action runs. | Wait until it ends. |
| Argument `<n>` is not known. Use /? for the list. | A start argument has a wrong form. | Correct the argument. |
| The settings file cannot be read. The default settings apply until you save a setting. | `DeviceInspector.prefs.json` is not valid JSON. | Correct the file, or delete it. |

## Links

- [Options dialog](options.md)
