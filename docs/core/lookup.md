# Device Lookup page

The Device Lookup page finds one device in the site, lists the collections of the site, and changes the membership of a collection for a list of devices. The lookup and the lists only read. The changes need **Enable Actions**.

## What it does

The page has three parts. The **Show** box picks the part:

- **Device Lookup** finds a device by name, serial number, MAC address, IP address or user. It shows the candidates and the card of the device that matched. The card holds the name, the resource ID, the domain, the operating system, the serial number, the MAC address, the last hardware inventory time, the last logon user, the distinguished name and the last logon in Active Directory.
- **Collections** lists the collections of the site, with a filter. **Use for Members and Batch** takes the selected collection to the next part.
- **Members and Batch** lists the members of one collection by its ID. It adds a list of devices to the collection, or removes a list of devices from it, with one confirmation.

The page reads the site with the SMS Provider and the site code of **Options**. It does not need an inspection of a device.

![The Device Lookup page with the card of CLIENT01](../images/lookup-page.png)

## When to use it

Use it to find a device when you know only its serial number, its MAC address or its user. Use it to see which collections exist. Use it to change the membership of many devices at one time.

## Requirements

- The SMS Provider and the site code in [Options](options.md).
- For the changes: **Enable Actions** is on, and the account in use can change the collection (see [Permissions](../reference/permissions.md)).

## Steps

### Find a device

1. Select **Device Lookup** in the sidebar.
2. Enter what you know about the device, then select **Find Device**, or press Enter.
3. When more than one device matches, the **Candidates** list shows them. Double-click a row to find that device.
4. View the card. Right-click rows and select **Copy Row as JSON** to copy them as JSON text.

The summary line says how the device matched, or why it did not.

### Mark a device for reimage

1. Find the device. Turn on **Enable Actions**.
2. Enter the ID of the reimage collection in the box. The ID has eight letters or digits.
3. Select **Mark for Reimage...**. The confirmation names the device and the collection. It warns that a deployment of that collection can erase the disk.
4. Select **Run**, **Dry Run** or **Cancel**.

### Remove a device from the site

1. Find the device. Turn on **Enable Actions**.
2. Select **Remove from Site...**. The confirmation shows the resource ID and says that the site loses the inventory and the history of the device.
3. Select **Run**, **Dry Run** or **Cancel**. After a real run, the page clears the card.

### List the collections

1. Pick **Collections** in the **Show** box, then select **List Collections**.
2. Type in the filter box to keep the rows whose ID or name holds the text.
3. Select a row, then select **Use for Members and Batch**. The page opens **Members and Batch** with the collection ID filled in.

![The Collections part of the Device Lookup page](../images/lookup-collections.png)

### Change the members of a collection

1. Pick **Members and Batch**. Enter the collection ID.
2. To see the members, select **List Members**. To remove some of them, select rows, then select **Remove Selected (N)...**, or right-click and select **Remove from Collection...**.
3. To add devices, enter one device name in each line of the list box. The buttons show the number of devices: **Add Devices (N)...** and **Remove Devices (N)...**.
4. Select the button. The confirmation shows a banner with the number of devices and their names. Select **Run**, **Dry Run** or **Cancel**.
5. The result list shows one row for each device.

![The confirmation of Add Devices, with the banner that shows the device count](../images/lookup-batch-confirm.png)

![The Members and Batch part of the Device Lookup page with the collection ID and two device names entered](../images/lookup-batch.png)

### Device Lookup page in the light theme

![The Device Lookup page in the light theme](../images/lookup-light.png)

## Options and settings of this page

| Control | Default | Meaning |
|---|---|---|
| Show box | Device Lookup | The part of the page. |
| Filter box (Collections) | Empty | The text that the collection ID or name holds. |
| Collection ID box | Empty | The eight-character ID of the collection that the part **Members and Batch** reads and changes. |

## Limits

- One batch holds 200 devices at most. A longer list is refused with the limit in the log line. A name that is not valid is refused and named in the log line. A name that appears twice counts once.
- The batch checks each device first. A device must have exactly one row in the discovery data of the site. An add needs that the device is a member of the limiting collection, and that no rule exists yet. A remove needs a direct rule. A device that fails a check shows **Skipped** with the reason, and the other devices go on.
- The tool refuses the built-in collections.
- A change of a collection starts one membership update and waits up to 60 seconds. The membership can change later than the result.
- A new inspection does not clear this page. It belongs to the site, not to one device.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| Set the SMS Provider and the site code in Options. | The site is not set. | Open **Options** and set both values. |
| The device was not searched. | The site did not answer. The log file has the reason. | Check the SMS Provider and the rights of the account in use on the site. |
| Mark for reimage: enter the ID of the reimage collection. | The ID is not eight letters or digits. | Enter the collection ID. |
| Members and batch: enter one device name in each line. | The list box is empty. | Enter the device names. |

## Links

- [Collections overview](https://learn.microsoft.com/intune/configmgr/core/clients/manage/collections/introduction-to-collections): Describes collections, direct rules and the limiting collection.
