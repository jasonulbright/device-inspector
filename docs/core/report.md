# Report page

The Report page reads a short health report of one device and lets you save it. The report has the sections that you pick. It only reads.

## What it does

**Read Report** reads every shown section in one WinRM connection to the inspected device. The sections are: Identity, Operating System, Hardware, Primary Network, Uptime, Pending Restart, BitLocker on the System Drive, Configuration Manager Client Cache, Microsoft Defender, TPM, Windows Firewall Profiles, Windows Update, Network Adapters, Blue Screens, Disk Health, Installed Software, Recent Event Log Errors and Vendor Updates. The page does not read Vendor Updates: that section shows **Not read**. A check box above the grid shows each section. A section that you clear is not read.

The grid lists one row for each value, with the section, the name and the value. A section that fails shows one row with the name **Status** and the value **Failed**. The reason is in the log file. The other sections stay.

![The Report page with the report of CLIENT01](../images/report-page.png)

## When to use it

Use it to hand a short report of a workstation to a person who has no access to the tool, or to check the state of a device before and after a change.

## Requirements

- An inspection of the device. The page reads the device of the last inspection.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md). The page needs no SMS Provider.

## Steps

### Read and save a report

1. Inspect the device.
2. Select **Report** in the sidebar.
3. Clear the check box of each section that you do not need.
4. Select **Read Report**. The summary line names the device and the time of the read.
5. To save the report, select **Export...**. Pick an HTML file or a text file. The window log says where the file went.
6. To put the report on the clipboard as text, select **Copy**.
7. Right-click rows of the grid and select **Copy Row as JSON** to copy only those rows as JSON text.

### Report page in the light theme

![The Report page in the light theme](../images/report-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Section check boxes | All on | The sections that **Read Report** reads. The page does not keep your choice for the next start. |

## Limits

- **Export...** and **Copy** use the last report that was read. They do not read the device again.
- A new inspection of another device clears the report.
- The page reads the device once for each selection. It does not refresh.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| Inspect a device, then select Read Report. | No inspection is open. | Inspect a device. |
| The report was not read. | The device did not answer over WinRM. The log file has the reason. | Check the name, the network and WinRM on the device. |
| Report: read the report first. | **Export...** or **Copy** ran before a read. | Select **Read Report**. |

## Links

- [Get-CimInstance](https://learn.microsoft.com/powershell/module/cimcmdlets/get-ciminstance): Describes the cmdlet that reads most values of the report.
