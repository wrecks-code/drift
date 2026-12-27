# Empty Workspace

Reference for `parts/landing/`.

Landing is the launcher on an empty workspace. It is a settings page (`"kind": "page"`, `"host": "launcher"`) with no service, files or helpers of its own: it runs inside `drift-launcher.service`, and its code is in `surfaces/launcher/` (`LandingWatch.qml`, `landing.js`, `SideColumns.qml`, `SideCard.qml`, `PullGhost.qml`). Switching off the launcher part takes Landing with it ([launcher](../launcher/README.md)).

## Settings

**When it comes up** (`landing.js`, pure functions): when the focused monitor lands on a workspace without windows and stays for a moment (Super+wheel passes empty ones). Not when only the focus moved to another monitor, and not right after the launcher's own jump to an empty workspace.

After a close only with `afterClose`, since [Workspaces](../workspaces/README.md) sends you back to the default workspace then (`driftWorkspaces.backToDefault`). Emptying a workspace by moving its last window away sends that monitor to its last workspace with windows when `toLastWorkspace` is on. `onPointer`: the pointer entering an empty screen brings it up there; Escape keeps it away until the pointer leaves. With Landing off nothing is asked of Hyprland.

**What it looks like:** no darkening, the other screens stay usable, the bar stays clickable (its exclusive zone), the keyboard is taken only on demand. It sits on the Top layer, so a bar popout or notification popup stacks above it.

The windows of the side screens wait at the edges as cards (`cardStyle`, `sideScreens`, `order`); a click moves that window here, with a still of its card flying to the middle. A card whose window was never drawn falls back to its icon. `recentPicks` lists up to five recent picks below the search. The dock rises together with it (`awaitingLanding` in the dock's `show.js`).

## Programs

**Scripts:** `qs -c launcher ipc call test landingState` prints what it shows, `landingPull <left|right> <index>` moves a card's window without the flight.

## Tests

**Tests:** `tests/unit/landing.test.mjs` (recorded `hyprctl` output), `tests/unit/test_launcher_settings.py`, and the `launcher` suite.
