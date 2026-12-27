# Overview

Reference for `parts/overview/` and `surfaces/overview/`.

Live workspace cards on Super+Tab (`drift-overview.service`, `qs -c overview`, optional).

## Settings

**Wallpaper:** the cards show each monitor's own picture when [Wallpaper](../wallpaper/README.md) is on "One per monitor" and `session.json` holds one for it, else the common picture (`wallpaper.js`). `livePreviews` off draws one picture when it opens (less GPU work).

**Look**: one look; the picked card shows its ring. The surface styles and the `style` key went.

## Keys

- Every monitor shows its own existing workspaces as scaled live previews in a column (top to bottom, lower workspace above); the keyboard works on the monitor it was opened on, clicks on all of them.
- A click on a card switches to that workspace at once, so its slide plays under the fading overview; a click on a window in a card focuses it, once the overview has let go of the keyboard.
- A window dragged onto another card moves there (`hl.dsp.window.move` with `follow = false`: Hyprland 0.56 ignores `silent`), and the overview stays open; a middle click or the close button on a hovered window closes it.
- The window the keys act on is the one under the pointer, else the picked card's last used one (shown selected): Shift+Up/Down moves it to the card before or after (Left/Right a column) and the pick goes with it, Delete closes it.

**Keys** (`part.json` `keys`): Super+Tab and Super+O both fire `driftoverview:toggle-<monitor>` for the monitor under the pointer, no process spawned ([signals](../../docs/PARTS.md#signals-between-parts)). A second press anywhere closes it. IPC `qs -c overview ipc call overview toggle|close|reload`. Inside it the list keys of [STANDARDS.md](../../docs/STANDARDS.md#behaviour) apply (`keys.js`: Tab and Down next, Left and Right a column, Page Up and Down a column, Home and End).

## Files and units

**Unit:** `bo_reuse=0`, a `memory-thp.conf` drop-in ([MEMORY.md](../../docs/MEMORY.md)). It keeps the monitor repainting while it is up (`motion/KeepAlive.qml`). Off means Super+Tab and Super+O do nothing.

## Tests

**Tests:** the `overview` suite (`tests/qml/overview/windows.qml`: keys, pointer, drag, Delete, Shift+Down, middle click against a stand-in Hyprland) and the nested checks `overview_keys`, `overview_last_gone`, `overview_drag` (a real pointer drag; `DRIFT_SHOWCASE_FRAMES` keeps a 60 fps recording). `part.json` names no suite of its own beyond it. `tests/unit/listkeys.test.mjs` (its keys are kit/qs/listkeys.js) and `overviewwallpaper.test.mjs`, and every surface runs `unit`, `selftest` and `probe`.


## Decisions

**Data:** workspaces and windows come from `hyprctl` JSON (`HyprQuery`), never from Quickshell's own monitor and workspace objects, which stay mostly empty after a fresh start on this Hyprland (`kit/qs/hypr.js`). It assigns only what changed, so a new array does not rebuild every card and preview. Windows stack tiled first, then floating (least recently focused first), fullscreen last. It opens once the workspaces are read, so no empty card flashes. A click on another monitor closes it: with "Focused monitor" nothing is mapped there, the overview's click-outside area reaches past its window and takes the press Hyprland hands it.
