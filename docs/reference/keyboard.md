# Keyboard

This page lists the keys that Device Inspector handles.

## What it does

The tool defines the keys Enter in the device box, Ctrl+F, Ctrl+B and Alt+Left. Every other key is the standard key of a Windows control.

## When to use it

Use this page to work without the mouse.

## Requirements

None.

## Keys

| Key | Context | Effect |
|---|---|---|
| Enter | The device box | Starts **Inspect**. |
| Ctrl+F | The window | Moves the focus to the page search. Up, Down and Enter select a suggestion. |
| Ctrl+B | The window | Hides or shows the page list. |
| Alt+Left | The window | Goes to the page that you came from. |
| Tab, Shift+Tab | The window | Moves the focus forward or back. |
| Space or Enter | A button | Selects the button. On a group header of the sidebar, it collapses or expands the group. |
| Space or Enter | The account texts of the footer | Opens the credential dialog, or clears the alternate credentials. |
| Right, Left | A group header of the sidebar | Expands or collapses the group. |
| Up, Down | A list or a grid | Moves the selection. |
| Esc | **Options**, a file dialog | Cancels the dialog. |
| Alt+F4 | The window | Closes the window and saves the window state. |

### Tab order

1. The sidebar, from the top: **Home**, then each group header followed by its pages (a collapsed group shows only the open page), and **Options**.
2. The Inspect bar: **Inspect**, the device box, the SMS Provider box, **Site Only**, **Export JSON**, **Export HTML**, then the connection row: **Connect**, **Disconnect**, **Ping** (when it shows), **Alternate Credentials**, **Recent Devices**, **WinRM Port**, **Use SSL**. A button that is off is skipped.
3. The open panel: on the Device panel, the action buttons, then the grid.
4. **Open Log File**, then the log.

The focus shows as a thin white frame on a button. A tooltip shows for the button that has the focus.

![The focus on Inspect](../images/focus-inspect.png)

## Limits

- The Applications filter box and the type list follow the Tab order of the panel.

## Troubleshooting

| Message | Cause | Fix |
|---|---|---|
| A key does nothing. | The step is running, or the button is off. | Wait for the overlay to end. Run **Inspect** to turn on the export buttons. |

## Links

None.
