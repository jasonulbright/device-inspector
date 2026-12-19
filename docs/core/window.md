# Window, connection and home page

This page covers the parts of the window that do not belong to one device panel: the connection row, the home page, the page search, the first setup and the start arguments.

## What it does

The connection row tests the WinRM connection to a device and then inspects it. The home page holds the pages that you pinned. The page search opens a page by a part of its title. The tool uses the Windows account that runs it. No part of the window takes an account or a password.

## When to use it

Use it to change to another device, to set the WinRM port or SSL, or to search for a page.

## Requirements

WinRM access to the device for **Connect**.

## Steps

### Connect to a device

1. Enter the device name in the **Device** box, or select it in **Recent Devices** (the last ten).
2. If the device uses another WinRM port or HTTPS, enter **WinRM Port** and select **Use SSL**. The tool saves the two values and uses them for each read and action.
3. Select **Connect**. The line below the row shows the authentication, the operating system, the client, the site and the pending restart. Then the tool inspects the device.

The window title names the device. A new connection clears the data of the device before it from each panel, and drops a late result of that device. **Disconnect** stops a running read and clears the panels. A device action that runs is not stopped. **Ping** shows only when **Show Ping Button** is on in **Options**.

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

## Labels

Buttons, headers, menu items, check boxes, field labels, group and row names, and window titles are in Title Case, for example **Client Logs** in the folder list and **Operating System (Device)** on the **Device** panel. Body text, messages and tooltips are in sentence case. A name that you create, such as a saved script or a folder that you add, keeps the spelling that you wrote. The settings keys and the page names that the settings save do not change, and a folder name of an older version still opens the folder.

## Limits

- A connection to an IP address fails with the signed-in account on most networks. The window shows a warning. Use the device name.
- The theme list has System, Dark and Light. It has no high contrast theme.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The settings file cannot be read. The default settings apply until you save a setting. | `DeviceInspector.prefs.json` is not valid JSON. | Correct the file, or delete it. |

## Links

- [Options dialog](options.md)
