# Execution History page

The Execution History page lists the run history of programs on the inspected device. It deletes history entries after it saves a copy, and it puts saved copies back.

## What it does

The **Show** box has two parts:

- **History Entries** lists the entries that the client keeps for the programs that it ran. Each row shows the user, the package ID, the state, the start, the end, the result code and the program. The detail box shows more values: the context, the result reason, an error, the reason why a delete is not possible, and the entry name.
- **Saved Copies** lists the copies that the tool saved on the device before a delete. Each row shows the time it was saved, the package ID, the program, whether the copy is complete, and the context.

A deleted entry can allow the client to run the program again when the deployment still targets the device. The delete does not start the program. This is the reason for the saved copy.

![The Execution History page of CLIENT01](../images/history-page.png)

## When to use it

Use it to see which programs ran, with which result. Use the delete when a program must run again on the device.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md).
- For a delete or a restore: **Enable Actions** is on.

## Steps

### List the history

1. Select **Execution History** in the sidebar.
2. Select **List History**.
3. Type text in the filter box to keep the entries that hold it.
4. Select **Resolve User Names** to replace the security IDs of the entries with user names.

### Delete Entries

1. Turn on **Enable Actions**.
2. Select up to 200 rows, then select **Delete Entries...** or right-click and pick **Delete Entries...**.
3. The confirmation names each entry. It says that the device saves a copy first, and that without an entry the client can run the program again. Select **Run**, **Dry Run** or **Cancel**.

A row with a reason in **Delete Not Possible** cannot be deleted. The window log names the reason.

### Restore saved copies

1. Pick **Saved Copies** in the **Show** box, then select **List History**.
2. Select the copies, then select **Restore Entries...**.
3. The confirmation says that an entry that exists with other data stays as it is. Select **Run**, **Dry Run** or **Cancel**.

A copy that is not complete cannot be restored.

### Execution History page in the light theme

![The Execution History page in the light theme](../images/history-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Show box | History Entries | The part of the page. |
| Filter box | Empty | The text that an entry holds. |

## Limits

- A delete or a restore takes at most 200 rows.
- The page reads the history of the device. It does not read the status messages of the site.
- A new inspection of another device clears the lists.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The execution history was not read. | The device did not answer, or the client is not installed. The log file has the reason. | Check WinRM and the client. |
| Execution history: select a row of the inspected device. | A delete ran with no row. | Select a row. |
| Execution history: a selected copy is not complete. | The saved copy is damaged. | Do not restore it. |

## Links

- [Client status](https://learn.microsoft.com/intune/configmgr/core/clients/manage/monitor-clients): Describes how to monitor Configuration Manager clients.
