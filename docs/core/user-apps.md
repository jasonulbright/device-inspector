# User Applications page

The User Applications page lists the applications that a signed-in user of the inspected device can use, and starts an install, an uninstall or a repair as that user. It also approves or denies an application request on the site.

## What it does

**List Applications** reads the signed-in users of the device and the applications of one of them (`CCM_Application` in `root\ccm\ClientSDK`). The **User** box lists the signed-in users. Each row shows the application, the publisher, the version, the install state, the pending job, the progress and the error. The detail box shows the allowed actions, the application ID and the revision.

![The User Applications page of CLIENT01 with no applications, because the signed-in user installed none](../images/user-apps-page.png)

## When to use it

Use it to see what a user sees in Software Center, to see why an application does not install for that user, and to start or cancel an operation for that user.

## Requirements

- An inspection of the device, and a user who is signed in on it. Without a signed-in user, the summary line says so.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md).
- For the actions: **Enable Actions** is on. **Approve Request...** and **Deny Request...** also need the SMS Provider and the site code in [Options](options.md).

## Steps

### List the applications of a user

1. Select **User Applications** in the sidebar.
2. Select **List Applications**. When one user is signed in, the page lists the applications of that user. When more than one user is signed in, the summary line names them: pick one in the **User** box, then select **List Applications** again. A change of the user clears the list.
3. Select a row to read its details.

### Install, uninstall or repair

1. Turn on **Enable Actions**.
2. Select up to 10 rows, then right-click and pick **Install...**, **Uninstall...** or **Repair...**.
3. The confirmation shows the user and the applications. Select **Run**, **Dry Run** or **Cancel**.
4. After the run, the page lists the applications again.

An entry is off when the client does not allow the operation now. The tooltip of the entry gives the reason, for example "The client does not allow Install for `<application>` now.".

### Cancel a pending job

Select a row that shows a pending job, then right-click and pick **Cancel Pending...**. A row with no pending job gives the reason "`<application>` has no pending job.".

### Approve or deny an application request

1. Select **Approve Request...**. The page reads the applications that the site offers to the user and that the client does not list.
2. Pick an application in the dialog, then select **OK**. The confirmation shows the application and the user.
3. To remove an approval, select one row, then right-click and pick **Deny Request...**.

The client installs an approved application after its next user policy.

### User Applications page in the light theme

![The User Applications page in the light theme](../images/user-apps-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| User box | The signed-in user, when only one is signed in | The user whose applications the page lists. |

## Limits

- An action takes at most 10 rows.
- The page lists only what the client of the user gives. An application that is not approved does not show.
- A new inspection of another device clears the list.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The applications were not listed. Check that the device is on, that WinRM is on and that a user is signed in. | No user is signed in, or the device did not answer. The log file has the reason. | Sign in a user on the device, or check WinRM. |
| User applications: select 10 rows or fewer. | An action had more than 10 rows. | Select fewer rows. |
| Approve application request: list the applications of the user first. | **Approve Request...** ran before a list. | Select **List Applications**. |

## Links

- [Manage applications from the client](https://learn.microsoft.com/intune/configmgr/apps/deploy-use/deploy-applications): Describes application deployment to users.
