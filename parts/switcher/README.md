# Window Switcher

Reference for `parts/switcher/` and `surfaces/switcher/`.

Alt+Tab with live previews (`drift-switcher.service`, `qs -c switcher`, optional). Windows are in most-recently-used order (`focusHistoryID`) on the monitor under the pointer; `scope` is that monitor's windows (from all its workspaces) or every window.

## Keys

Tab, Shift+Tab or the arrow keys step while Alt is held, releasing Alt switches, Escape or a click outside cancels, a click on a window picks it.

**Keys:** the binds are in `hypr/drift/binds.lua` (the part has no `keys` in `part.json`, because a release flag is involved): Alt+Tab and Alt+Shift+Tab fire `driftswitcher:next-<monitor>` and `prev-<monitor>`; Alt's release and Tab's release fire `driftswitcher:commit`, non-consuming and transparent so apps and games still see every Alt release.

The panel opens only once Alt is held past `holdMs` (200 ms): a quick Alt+Tab goes straight to the previous window and never shows it.

From the first Tab until that is clear, the switcher holds the keyboard with an invisible window to see the release itself, since Hyprland's bind alone missed quick taps.

That grab ends on its own when `hyprctl` never answers or Alt's release is lost, so no window can eat every key with nothing on screen.

`driftswitcher:release` is for a mouse button's release, through a Solaar rule ([SETTINGS.md](../../docs/SETTINGS.md#host-settings)); a tap switches, after a hold the panel stays open to pick with a click.

**Lone window:** with nothing else on the monitor it goes to an empty workspace instead (`drift.switcher_empty` in `hypr/drift/workspaces.lua`, [Workspaces](../workspaces/README.md)); without monitors listed there Alt+Tab does nothing.

## Files and units

**Unit:** `bo_reuse=0`, a `memory-thp.conf` drop-in ([MEMORY.md](../../docs/MEMORY.md)); it keeps the monitor repainting while up. Off means Alt+Tab and the mouse's top button do nothing.

## Programs

IPC `qs -c switcher ipc call switcher next|commit|release|close|reload`.

## Tests

**Tests:** the suite `switcher` (`tests/qml/switcher/windows.qml`: three monitors, real keys and clicks, a quick tap that never shows the panel).

## Decisions

**Layout:** `fit.js` shrinks the previews (more columns, fewer rows) until the rows fit the monitor, down to 60 px; below that the grid scrolls and keeps the pick in view. Under a resting pointer, hover picks only after the pointer moves.
