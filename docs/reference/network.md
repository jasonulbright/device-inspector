# Network

This page lists every outbound call of Device Inspector.

## What it does

The page names each connection, its target and the reason.

## When to use it

Use this page to set a firewall rule or to check what the tool sends.

## Requirements

None.

## Calls

| Call | Target | When | Content |
|---|---|---|---|
| ConfigurationManager module | The SMS Provider computer, through the site drive that the console module opens | **Inspect** with an SMS Provider | `Get-CMSite`, `Get-CMDevice` and `Invoke-CMWmiQuery` (WQL `SELECT`). The ports are those of the console. |
| WinRM remote script block | The device, TCP 5985 (HTTP) by default | **Inspect** with no **Site Only** | `Invoke-Command` with one script block that reads the device. |
| WinRM remote script block (Logs panel) | The device, TCP 5985 (HTTP) by default | **List Logs**, and the selection of a log | `Invoke-Command` with one script block that lists the client log folder, or one that reads the last lines of one log with `Get-Content -Tail`. |
| WinRM remote script block (Cache panel) | The device, TCP 5985 (HTTP) by default | **List Cache**, and **Delete from Cache...** | `Invoke-Command` with one script block that reads `CacheConfig` and `CacheInfoEx` of `root\ccm\SoftMgmtAgent`, or the delete action. |
| WinRM remote script block (pages) | The device, TCP 5985 (HTTP) by default | The list or read button of **Services**, **Processes**, **Health**, **Baselines**, **Device Details**, **Deployments**, **Endpoint Protection** and **App-V 4.6** | `Invoke-Command` with script blocks that read the device. |
| WinRM remote script block (actions) | The device, TCP 5985 (HTTP) by default | **Run** or **Dry Run** of an action | `Invoke-Command` with the script block of the action. |
| ConfigurationManager module (collection variables) | The SMS Provider computer | **Read Details** for **Collection Variables**, after an inspection that read the site | `Get-CMDevice`, a `SELECT` on `SMS_FullCollectionMembership` and `Get-CMDeviceCollectionVariable`. |
| The suite release check on `api.github.com` | GitHub | At the start of the window, at most once a day, in a suite install. Also **Check for Update** on **Program Update**. | The check for a newer suite version. |
| `https://api.github.com/repos/jasonulbright/device-inspector/releases/latest` | GitHub | At the start of a copy that is not in a suite install, when **Check for Update at Start** is on and the interval passed. Also **Check for Update** on **Program Update**. | The check for a newer release. |
| Download from `https://github.com` | GitHub | **Install Update** with **Run**, in a suite install | The suite installer and its `checksums.txt`. |
| `https://<management point>/CCM_Client/ccmsetup.exe`, then `http` when HTTPS fails | The management point, from the device | A client installation | The device downloads `ccmsetup.exe` and checks it before it runs. |

The tool sends no user data and no telemetry. To stop the check at the start of a copy that is not in a suite install, clear **Check for Update at Start** in [Options](../core/options.md).

Some functions that have no page in the window make other calls when you call them from PowerShell. For example, `Get-DeviceInspectorUpdateState` connects to `api.github.com`, and `Get-DeviceInspectorPolicyBody` connects to the management point. The Remote Access page reads the WinRM state of a device over DCOM. See [Module functions](module-functions.md).

## Steps

None.

## Limits

The tool does not change a proxy setting. A failed automatic update check does not stop the tool. It tries again at the next start.

## Troubleshooting

See [Troubleshooting](../troubleshooting.md).

## Links

- [Windows Remote Management](https://learn.microsoft.com/windows/win32/winrm/portal): Describes WinRM and its ports.
