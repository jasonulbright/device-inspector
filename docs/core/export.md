# Export

Export JSON and Export HTML save the inspection to a file.

## What it does

**Export JSON** writes all data of the inspection as JSON (UTF-8 without a byte order mark, dates in ISO 8601 UTC). **Export HTML** writes a self-contained report page.

## When to use it

- Use the JSON file to keep the data or to process it in a script.
- Use the HTML file to share the data with a person.

## Requirements

An inspection. Before **Inspect**, both buttons are off.

## Steps

### Export an inspection

1. Select **Inspect** and wait for the result.
2. Select **Export JSON** or **Export HTML**. The buttons are at the right end of the Inspect bar.
3. In the **Save As** dialog, keep the name `DeviceInspector-<device>-<yyyyMMdd-HHmmss>` or enter another. The dialog opens in the `reports` folder of the site (`%LOCALAPPDATA%\AppPackagerData\sites\<SITE>\tools\device-inspector\reports`), or in the `Reports` folder beside the script when no site is chosen.
4. Select **Save**. The log writes "Exported JSON:" (or HTML) and the path.

![The Save As dialog of Export JSON](../images/export-save-dialog.png)

![The log after both exports](../images/exported.png)

Select **Cancel** in the dialog to stop. The tool writes nothing.

## Options and settings of this page

| Button | File | Content |
|---|---|---|
| **Export JSON** | `.json` | All data, with every list entry, the inventory check (`InventoryCheck`) and the update verdict (`PatchVerdict`). Each pending update has `ErrorCode` and `ErrorText`. `ErrorText` is empty when the code is 0 or has no known text. |
| **Export HTML** | `.html` | One page with the same data, with the update verdict at the top. The page has no script and no external resource. |

## Limits

- The files hold the data of the last inspection. A change of the boxes does not change them.
- The HTML page lists the entries of the lists that it shows. Its Installed applications table has one row for each uninstall registry key of the device, with the name, version, publisher, install date, type, view and key name. It omits the client application policy entries, with their install and evaluation states. Use the JSON file for the complete inspection. The command-line report defaults to at most 25 entries in each of the collections, deployments, updates and applications lists. Use `-MaximumListedItems` to change this. See [Command line](command-line.md).

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| Export JSON failed: ... (dialog **Export**) | The tool could not write the file. | Choose a folder that your account can write to. When the reports folder does not exist and the tool cannot create it, make the site folder writable (or the application folder, when no site is chosen), or ask an administrator to create the folder. Then export again. |

## Links

None.
