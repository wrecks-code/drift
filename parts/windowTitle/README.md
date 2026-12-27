# Window Title

Reference for `parts/windowTitle/`

The bar widget for the focused window of each monitor. Every bar names the window of its own monitor: the focused one, else the one last focused on that monitor's workspace.

## Settings

- **Pill:** `TitlePill.qml` draws the app icon and the title. The title is in a `BarDetail`, so `display` folds it away; the icon is the short form and shows in the compact form whatever `showIcon` says.
- `titleMode` writes the window title, the app name or "App — title"; the app's own name is cut off the end of a title ("Page - Brave" shows "Page").
- `titleWidth` (default 600 px, grows with the bar's size) ends longer titles in `…`.
- With `dimInactive` the title fades and the icon turns grey while another monitor has the focus.
- With no window on the workspace the pill is hidden; app and title are held while it animates out, so it leaves with its content. No wheel and no middle click.
- **Migrations:** `greyInactive` is now `dimInactive`, `maxWidth` is `titleWidth`, `dimPercent` is gone.

## Files and units

There is no `.js` of its own.

- **Data:** `Focused.qml` picks the window per monitor and workspace by name, never by id (Quickshell can report every workspace id as -1; names are unique). Windows tagged `drift-skip` are never named. The last focused window of each workspace is remembered.
- Where Quickshell's own objects miss a workspace or a window, the answer comes from Hyprland itself: `Widget.qml` asks `HyprQuery` for monitors and clients at start and again after `openwindow`, `closewindow`, `movewindowv2`, `workspacev2`, `focusedmonv2` and `moveworkspacev2`, and after a title change Quickshell has no title for; an ask during a running one is repeated after it, so the answer is never older than the event.
- App names and icons come from `AppInfo` (`kit/qs`).

## Programs

- **Click:** `activate()` focuses the window through the Wayland handle, else through `hl.dsp.focus` on its address.

## Tests

The suite `hyprevents` (part.json `suites`) runs the widget on three monitors against a fake Hyprland in `tests/qml/hyprevents/shell.qml`; the cases for a lost workspace and Hyprland-only windows are in `tests/qml/barhost/shell.qml`.

## Decisions

It has no popout: a click focuses the window, because a popout would repeat the window switcher. Both are listed under `exceptions` in part.json (`popout`, `activate`), as is the right click for the settings page like on every widget.

For the contract and its exceptions, see [WIDGETS.md → The contract](../../docs/WIDGETS.md#the-contract).
