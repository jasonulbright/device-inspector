# Event Monitoring page

The Event Monitoring page shows the events of the Configuration Manager client of the inspected device while they happen. It only reads.

## What it does

**Start Watching** opens a watch on the client events of the device (`root\ccm\Events`). The device sends each event over WinRM. The grid shows the time and the event class of each event, and the download source when the event is a policy download. **Stop Watching** ends the watch. **Clear** empties the grid. The grid keeps the last 500 events.

Select an event to read its values in the detail box. For an event that starts a policy download, **Read Policy Body** reads the policy from the management point and shows its XML.

![The Event Monitoring page with a watch of CLIENT01 before the first event](../images/monitor-page.png)

## When to use it

Use it when you start a client action, for example a policy cycle, and want to see at once what the client does.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md).

## Steps

1. Inspect the device.
2. Select **Event Monitoring** in the sidebar.
3. Select **Start Watching**. The summary line says "Connecting to `<device>`...", then "Watching `<device>`.".
4. Start an action on the device, for example the Machine Policy Cycle on the Client Actions page. The events show in the grid.
5. To read a policy, select an event that starts a policy download, then select **Read Policy Body**.
6. Select **Stop Watching**.

The page does not stop the watch when you change to another page. It stops the watch when you inspect another device, and when you close the window.

### Event Monitoring page in the light theme

![The Event Monitoring page in the light theme](../images/monitor-light.png)

## Options and settings of this page

None. The page uses the WinRM port and the SSL setting of the connection. See [Window, connection and home page](window.md).

## Limits

- One watch runs at a time.
- The grid keeps the last 500 events. An older event goes out.
- A policy body read goes from this computer to the management point of the watched device.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The watch did not start. Check that the device is on and that WinRM is on. | The device did not answer. The log file has the reason. | Check WinRM on the device. |
| The watch stopped. | The events could not be read. The log file has the reason. | Start the watch again. |
| Event monitoring: select a policy download event of the running watch. | **Read Policy Body** needs a policy download event and a running watch. | Select such an event while the watch runs. |

## Links

- [Client events in WMI](https://learn.microsoft.com/intune/configmgr/develop/reference/core/clients/client-classes/client-wmi-classes): Lists the classes of the client.
