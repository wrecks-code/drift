# Desktop Menu

Reference for `parts/desktop/` and `surfaces/desktop/`.

A right click on the empty desktop (an empty workspace, the gaps around windows, Landing) opens a menu at the pointer: **Next wallpaper**, **Keep this wallpaper** (only with an online source, as on the Wallpaper page), **Wallpaper settings…**, **Dock settings…**, **Display settings…**, **Open terminal** (`xdg-terminal-exec`, the terminal of Settings → Default Apps) and **Drift settings…**.

## Settings

The part has no settings page.

## Keys

Escape, a click outside (on any monitor), a right click on a window, a workspace switch or a new window close it.

**How a right click gets here:** `hypr/drift/binds.lua` binds `mouse:273` without a modifier, `non_consuming`, so every plain right click still reaches what is under the pointer, and it fires `driftdesktop:toggle-<monitor>`.

The surface then asks Hyprland once (`cursorpos`, `monitors`, `clients`, `layers`, over the request socket, no process) and `desktop.js` decides: the menu opens only when no window of a workspace that monitor shows is under the pointer, no fullscreen window is on it at all, and no layer is there but the wallpaper (Background), Landing (`drift-launcher` on Top) and the menu's own.

Super+right-drag (resize) has a modifier and never reaches it.

## Programs

**What the entries run:** Next is `DriftSession.nextWallpaperCommand` (`drift-wallpaper next`), Keep is `drift-wallpaper keep`, which prints the file it saved; the menu then sends a notification with that name (the picture as its icon), or one that there was nothing to keep.

Both act on the common picture: with "One per monitor" a monitor with its own picture keeps it, whichever monitor was clicked (the script has no per-monitor `next` or `keep`).

The settings entries are `drift settings driftWallpaper | driftDock | driftDisplays`, and plain `drift settings`.

Every entry runs once the menu has left and let the keyboard go (`SurfaceState.closeThen`).

**Look:** the panel is `MenuPanel` (kit/qs), the same one the dock's right-click menu uses; its corner sits at the pointer and turns away from a screen edge (`desktop.js` `place`).

## Tests

**Tests:** `tests/unit/desktop.test.mjs` (what counts as the empty desktop, where the panel goes) and `tests/qml/desktop/shell.qml` (`drift test desktop`: opens on an answer, a right click on the panel leaves it, one elsewhere closes it).

## Decisions

No click-catching window on the Bottom layer: Landing covers every empty workspace on the Top layer, so the layer under it would never get the click, and one full-screen window per monitor would stay mapped all the time (about 45 MiB each, [MEMORY.md](../../docs/MEMORY.md)).

So the menu's window (`drift-desktop`, Overlay layer, the keyboard while it is open) exists only while the menu is up, and wallpaper transitions and games have nothing over them.
