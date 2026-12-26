# Getting started

This page shows how to install Device Inspector, set the SMS Provider, and inspect the first device.

## What it does

Device Inspector has 33 views in the sidebar: Home, and 32 views in six groups (Devices, Inventory, Software Distribution, Monitoring, Client Agent and Tools). The groups collapse. The Home view shows the pages that you pinned. See [The window](core/window.md). The Device List view finds devices of the site by name or collection. The other views show one device. It reads the site with ConfigurationManager cmdlets and WQL `SELECT` queries through `Invoke-CMWmiQuery`, and reads the device with one remote script block (`Invoke-Command`). See [Read-only design](reference/read-only-design.md). The inspection never changes the site or the device. The actions change them only when you turn on **Enable Actions** and confirm. See [Actions](core/actions.md).

## When to use it

Use this page on a new installation, or when you connect the tool to a different site.

## Requirements

- Windows 10, Windows 11 or Windows Server 2016 or later.
- Windows PowerShell 5.1. PowerShell 7 also works for the command-line script.
- .NET Framework 4.7.2 or later.
- Network access from this computer to the SMS Provider computer.
- WinRM access from this computer to the device, for the live device reads.
- A Windows account with local administrator rights on the device (WinRM). For the site, a domain admin account that is a local administrator of the SMS Provider computer needs no Configuration Manager role. An account with other rights on the site is not tested. For another account, check the Configuration Manager roles and scopes in your site. This was tested on the lab only.
- The Configuration Manager console on this computer. The tool reads the site with the ConfigurationManager PowerShell module, which comes only with the console. Without the console, the tool stops at start with a message (see below). A device-only inspection needs the module too, because the start check runs first.
- A window of at least 1024 by 640 pixels. The first start opens the window maximized. A later start restores the size and the position of the window.

The window connects with the Windows account that runs it. To use another account for the SMS Provider and for every device, select **Alternate Credentials** in the window. The tool holds that password in memory only and stores no password. See [Alternate credentials](core/window.md#use-alternate-credentials). The command-line script accepts `-Credential` for both connections. See [Command line](core/command-line.md).

## Steps

### Install

1. Download `DeviceInspector-<version>.zip` from the Releases page of the project.
2. Extract the zip to a folder that your account can write to. The tool writes its global files next to the script. It writes the data of a site below `%LOCALAPPDATA%\AppPackagerData`. See [Options](core/options.md#sites).
3. Start the tool from a PowerShell prompt in the folder:

   ```powershell
   powershell -ExecutionPolicy Bypass -File start-deviceinspector.ps1
   ```

   You can also right-click `start-deviceinspector.ps1` and select **Run with PowerShell**.

At the first start with no SMS Provider, the setup opens. It asks for the site. See [First setup](core/window.md#first-setup).

![Device Inspector at the first start](images/start-first-run.png)

The status bar says "Enter a device name and select Inspect | read only". The version shows under the title in the sidebar.

### Inspect the first device

1. Select **Options**. Enter the SMS Provider computer, for example `sms01.example.com`, and the site code, for example `XYZ`. Select **OK**. See [Options dialog](core/options.md).
2. In the first box, enter the device name, for example `WS01`.
3. Check that the second box shows the SMS Provider computer. The box is read-only. The footer shows the site code and the SMS Provider at the right end: `Site XYZ`, a middle dot, and `sms01.example.com`. Select the footer text to open **Options**.
4. Select **Inspect**. A progress overlay shows "Connecting...", then "Reading the site and the device...".
5. Review the summary line and the table on the **Device** panel.

![The Device panel after Inspect](images/device-panel.png)

An SMS Provider with no site code is an error. In Options, **OK** opens a message box with the title **Device Inspector**, and the dialog stays open. On the Inspect bar, **Inspect** opens a message with the title **Inspect** and does not run. Both messages say "An SMS Provider needs a site code. Enter it in Options.".

![The message of the Options dialog for an SMS Provider with no site code](images/options-needs-site-code.png)

The sidebar shows the views. A view is a panel or a page. See [Documentation](index.md) for the page of each view, and [Inspect bar](core/inspect.md) for every control. Some views connect to the device only when you select their list or read button, for example **List Services**.

### Leave one source out

- To read only the device, leave the SMS Provider empty.
- To read only the site, select **Site Only**.

The tool saves the device name and **Site Only** when you select **Inspect** with valid inputs. It saves an SMS Provider that is not empty on **Inspect**, and on **OK** in Options.

### Start the tool on a computer without the console

The tool checks for the console at start. When the ConfigurationManager module is not found, a message box says so and the tool ends. Install the console, then start the tool again.

![The message at start when the console is not installed](images/start-console-missing.png)

### Check for a newer version

The [Program Update](core/program-update.md) page checks for a newer version of the tool.

### Start the tool again

The tool keeps the device name, the SMS Provider and the settings. It does not keep the inspection or the alternate credentials. The window opens on **Home**.

![The window after a restart](images/start-reopen-saved-state.png)

## Options and settings of this page

None. See [Options dialog](core/options.md) and [Settings](reference/settings.md).

## Limits

- The tool is tested on one lab site with one primary site and one SMS Provider.

## Troubleshooting

See [Troubleshooting](troubleshooting.md).

## Links

- [Introduction to Configuration Manager](https://learn.microsoft.com/intune/configmgr/core/understand/introduction): Explains the site and its clients.
- [Fundamentals of role-based administration](https://learn.microsoft.com/intune/configmgr/core/understand/fundamentals-of-role-based-administration): Describes the security roles, including Read-only Analyst.
