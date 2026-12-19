# Maintenance Windows page

The Maintenance Windows page lists the maintenance windows of the inspected device, shows them as a calendar, and creates, deletes and restores local windows. It reads the windows that the client holds.

## What it does

The **Show** box has three parts:

- **Windows** lists the windows of the client. Each row shows the type, the source (**Site** or **Local**), whether the window is effective, the window ID and the schedule.
- **Calendar** shows the open times of the next 7, 14 or 31 days. Each row shows the start, the end, the type, the source and the schedule. **Hide Business Hours** leaves the business hours out.
- **Saved Copies** lists the copies of local windows that the tool saved on the device before a delete.

A **Site** window comes from a collection of the site. A **Local** window exists only on the device.

![The Maintenance Windows page of CLIENT01](../images/windows-page.png)

## When to use it

Use it to see when an install or a restart can run on a device. Use the local window to change that time on one device, for example to test a deployment.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md).
- For a create, a delete or a restore: **Enable Actions** is on.

## Steps

### List the windows

1. Select **Maintenance Windows** in the sidebar.
2. Select **List Maintenance Windows**.
3. Pick **Calendar** and a number of days to see the open times.

![The Calendar part of the Maintenance Windows page](../images/windows-calendar.png)

### Create a local window

1. Turn on **Enable Actions**.
2. Enter the start in the form `yyyy-MM-dd HH:mm`. The time is the time of the device.
3. Enter the length in minutes, from 5 to 1439. Pick the type: **All Programs**, **Program**, **Restart Required**, **Software Update**, **Task Sequence** or **Business Hours**.
4. Select **Create Maintenance Window...**. The confirmation shows the type, the start and the minutes. Select **Run**, **Dry Run** or **Cancel**.

### Delete local windows

1. Select the rows of local windows, then select **Delete Maintenance Windows...**. To delete every local window, right-click and pick **Delete All Local Maintenance Windows...**. **Delete All Local Maintenance Windows...** does not take the rows of the type that the grid calls "Non-working hours". **Delete Maintenance Windows...** can delete a selected row of that type.
2. The confirmation names each window. It says that the device saves a copy first. Select **Run**, **Dry Run** or **Cancel**.

A site window cannot be deleted here. The policy of the site creates it again.

### Restore saved copies

1. Pick **Saved Copies**, then select **List Maintenance Windows**.
2. Select the copies, then select **Restore Maintenance Windows...**. A copy that is not complete cannot be restored.

### Maintenance Windows page in the light theme

![The Maintenance Windows page in the light theme](../images/windows-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Show box | Windows | The part of the page. |
| Days box | 7 Days | The length of the calendar. |
| Hide Business Hours | Off | Leaves the business hours out of the calendar. |
| Minutes box | 60 | The length of a new window. |
| Type box | All Programs | The type of a new window. |

## Limits

- The page creates and deletes only local windows.
- The calendar shows the windows that the client holds now. A change of a collection of the site shows after the client gets its policy.
- A new inspection of another device clears the lists.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The maintenance windows were not read. | The device did not answer, or the client is not installed. The log file has the reason. | Check WinRM and the client. |
| Create window: enter the start as yyyy-MM-dd HH:mm. | The start has another form. | Enter the start in the form that the box shows. |
| Create window: enter 5 to 1439 minutes. | The length is out of range. | Enter a number from 5 to 1439. |
| Delete maintenance windows: only a local window can be deleted. | A site window is selected. | Select a local window. |

## Links

- [How to use maintenance windows](https://learn.microsoft.com/intune/configmgr/core/clients/manage/collections/use-maintenance-windows): Describes the types of maintenance windows.
