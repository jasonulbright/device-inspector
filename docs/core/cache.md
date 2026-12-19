# Cache panel

The Cache panel lists the content in the client cache of the inspected device. With **Enable Actions** on, it deletes one item.

## What it does

**List Cache** reads the client of the device over WinRM: the cache location and size (`CacheConfig`) and the cache items (`CacheInfoEx`) of `root\ccm\SoftMgmtAgent`. Each row shows the content ID, the version, the size, the reference count, whether the content persists in the cache, the last reference time and the folder. The summary line shows the used size and the configured cache size.

**Delete from Cache...** is in the right-click menu of a row. It is an action: it needs **Enable Actions**, a confirmation, and it goes to the action log. See [Actions](actions.md).

![The Cache panel of CLIENT01](../images/cache-page.png)

## When to use it

Use it when the cache holds content that you want the client to download again, or to free space.

## Requirements

- An inspection of the device.
- WinRM to the device, and an account with the rights in [Permissions](../reference/permissions.md). The panel needs no SMS Provider.

## Steps

1. Inspect the device.
2. Select **Cache** in the sidebar.
3. Select **List Cache**.
4. To delete an item, turn on **Enable Actions**, right-click the row and select **Delete from Cache...**.

## What is not deleted

The menu entry is off, and the device refuses the delete, for:

- content that persists in the client cache (the deployment type, package or program says **Persist content in the client cache**);
- content with a reference count above 0, because a deployment uses it now.

The tool never forces a delete and never removes files from the cache folder itself. After a delete the device reads the cache again. When the item is still there, the run fails.

### Cache in the light theme

![The Cache panel in the light theme](../images/cache-light.png)

## Limits

- The panel shows content IDs, not the names of applications or packages.
- The panel reads the persist setting from `PersistInCache`, or from `DeploymentFlags` when the client leaves `PersistInCache` empty.
- A new inspection of another device clears the list.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| The cache was not read. Check that the device is on, that WinRM is on and that the client is installed. | The device did not answer, or it has no Configuration Manager client. The log file has the error. | Check the name, WinRM and the client. |
| The item is not in the client cache now. | The client removed it after the list was read. | Select **List Cache** again. |
| The client kept the item. It is still in the cache. | The client did not delete it. | List the cache again. Check `CAS.log` in the [Logs panel](logs.md). |

## Links

- [Configure the content cache for Configuration Manager clients](https://learn.microsoft.com/intune/configmgr/core/clients/manage/configure-client-cache): Describes the client cache and says not to delete its files by hand.
