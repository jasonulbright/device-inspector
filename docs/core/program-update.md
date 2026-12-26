# Program Update page

The Program Update page checks for a newer version of Device Inspector. A suite install can also install the newer suite release from this page. The page needs no device.

## What it does

**Check for Update** asks GitHub for the latest release. The grid shows **Source** (Suite or Release), **Current Version**, **Latest Version**, **Update Available** and **Release Page**. The check sends no device data.

A copy outside a suite install also checks at start, when **Check for Update at Start** is on in [Options](options.md) and the interval passed. The log then says that an update is available.

## When to use it

Use it to see whether your copy is current, or to update a suite install.

## Requirements

- Network access from this computer to GitHub.
- For **Install Update**: a suite install, a newer suite release, **Enable Actions** on, and no running action on this computer.

## Steps

### Check for an update

1. Select **Program Update** in the sidebar.
2. Select **Check for Update**.

### Install the update in a suite install

1. Save your work in the other suite tools. The installer replaces every suite tool.
2. Turn on **Enable Actions**.
3. Select **Check for Update**, then select **Install Update**.
4. Review the confirmation. Select **Run**, **Dry Run** or **Cancel**.

The tool downloads the suite installer and checks its SHA-256 and its signature. The window closes, then the installer runs. A dry run downloads nothing.

A copy that is not part of a suite install cannot update itself. Get the new version from the release page.

## Options and settings of this page

None. The check at start has its settings in **Options**, in the **Updates** section.

## Limits

- **Install Update** is on only for a suite install.
- The page installs a suite release, not a release of Device Inspector alone.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The update check gave no answer. | GitHub did not answer. | Check the connection and try again. |
| The update check failed. Check the connection. The log file has the reason. | The check stopped on an error. | Review the log file. |
| Install Update: select Check for Update first. No suite update is ready. | No check found a newer suite release. | Select **Check for Update**. |
| Install Update: the update did not start. The log file has the reason. | The download or the check of the installer failed. | Review the log file. |

## Links

None.
