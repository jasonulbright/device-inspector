# Endpoint Protection page

The Endpoint Protection page shows the Microsoft Defender Antivirus state of the inspected device. It starts a scan and turns real-time protection on or off. A change needs **Enable Actions** and a confirmation.

## What it does

**Read Status** reads the state of the device with `Get-MpComputerStatus` over WinRM. The grid shows **Running Mode**, **Antivirus Enabled**, **Real-Time Protection**, **Tamper Protection**, **Signature Version**, **Signatures Updated**, and the start and end times of the last quick scan and the last full scan.

## When to use it

Use it to check the protection state of one device, or to start a scan on it.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md).
- **Enable Actions** is on for the scan and protection buttons, and the inspection reached the device. See [Actions](actions.md).

## Steps

### Read the state

1. Select **Endpoint Protection** in the sidebar.
2. Select **Read Status**.

### Start a scan

1. Turn on **Enable Actions**.
2. Select **Quick Scan** or **Full Scan**.
3. Select **Run**, **Dry Run** or **Cancel**.

The device starts `MpCmdRun.exe`. The tool waits until Defender records the start of the new scan, for at most 60 seconds. It does not wait for the end of the scan. A full scan can use much CPU and disk time.

### Turn real-time protection on or off

1. Turn on **Enable Actions**.
2. Select **Turn On Real-Time Protection** or **Turn Off Real-Time Protection**.
3. Review the confirmation. Select **Run**, **Dry Run** or **Cancel**.

After **Turn Off Real-Time Protection**, the device has no real-time protection until you turn it on again or a policy restores it. The tool reads the state back. A run succeeds only when the device reports the new state.

## Options and settings of this page

None.

## Limits

- Tamper protection keeps real-time protection on. The tool does not turn it off.
- A policy can keep the old state of real-time protection.
- A new inspection clears the page.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The Defender state was not read. Check that the device is on, that WinRM is on and that Defender is installed. The log file has the reason. | The read failed. | Check the device and WinRM, then select **Read Status** again. |
| Microsoft Defender Antivirus is not active on the device. ... | Defender Antivirus is off, for example because another product protects the device. | Use the product that protects the device. |
| Tamper protection keeps real-time protection on. Nothing changed. | Tamper protection is on. | Change the setting where your site manages tamper protection. |
| The device kept real-time protection `<on or off>`. A policy or tamper protection decides this setting. | The device did not report the new state. | Check the policy of the device. |

## Links

- [Set-MpPreference](https://learn.microsoft.com/powershell/module/defender/set-mppreference): Describes the setting of real-time protection.
- [Tamper protection overview](https://learn.microsoft.com/defender-endpoint/tamper-protection-overview): Describes the settings that tamper protection keeps.
