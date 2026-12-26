# Status Messages page

The Status Messages page lists the status messages that the site holds for the inspected device. It reads the site, not the device.

## What it does

**List Messages** reads the status messages of the device from the SMS Provider. The boxes limit the list:

- **Period**: 1 hour, 4 hours, 24 hours, 72 hours or 168 hours.
- **Severity**: All, Information, Warning or Error.
- **Component**: the name of a component, for example `Software Distribution`.
- **Exact Computer Name** limits the list to the messages that carry exactly the name of the device.

Each row shows the time, the severity, the message ID, the computer, the module and the component. **Read Message Text** reads the text of the selected messages from the site and shows it in the detail box, with the attributes of the message.

![The Status Messages page of CLIENT01 with no rows, because the device sent no message in the period](../images/messages-page.png)

## When to use it

Use it to see what the site knows about a device: the messages of a deployment, of the client install and of the inventory. It answers the question "what did the site receive from this device".

## Requirements

- An inspection of the device with an SMS Provider. The button is off for a device-only inspection.
- Your account can read status messages on the site. See [Permissions](../reference/permissions.md).

## Steps

1. Inspect the device with the SMS Provider set.
2. Select **Status Messages** in the sidebar.
3. Pick the period and the severity. Enter a component if you need one.
4. Select **List Messages**. The summary line gives the number of messages.
5. Select one row or more. Select **Read Message Text**. The detail box shows the text of the selected row.
6. Right-click rows and select **Copy Row as JSON** to copy them as JSON text.

### Status Messages page in the light theme

![The Status Messages page in the light theme](../images/messages-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Period box | 24 Hours | How far back the list reads. |
| Severity box | All | Which severities the list holds. |
| Component box | Empty | The component that the list holds. |
| Exact Computer Name | Off | Limits the list to the exact name of the device. |

## Limits

- **Read Message Text** reads at most 500 messages at one time.
- The list shows what the site received. A message that the device did not send yet is not in it.
- A new inspection of another device clears the list.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| Status messages: inspect a device with an SMS Provider first. | The inspection has no site. | Set the SMS Provider in **Options** and inspect again. |
| The status messages were not read. Check the SMS Provider and the rights of the account in use on the site. | The site did not answer. The log file has the reason. | Check the SMS Provider and your role. |
| Status messages: select 500 messages or fewer. | **Read Message Text** had more than 500 rows. | Select fewer rows. |

## Links

- [About status messages](https://learn.microsoft.com/intune/configmgr/core/servers/manage/use-status-messages): Describes status messages and their severities.
