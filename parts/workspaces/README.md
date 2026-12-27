# Workspaces

Reference for `parts/workspaces/` (settings id `driftWorkspaces`) and `hypr/drift/workspaces.lua`.

## Settings

(settings id `driftWorkspaces`; `parts/workspaces/`: `defaults.js`, `apply.py`, the page `Settings.qml` "Workspaces" under Settings → Windows & Workspaces).

`monitors` (default `[]`) lists monitors left to right, each `{"desc": "<description as hyprctl monitors shows it>", "default": 21, "names": [], "namesBefore": [], "keep": [], "persistent": false}` (`desc:` in front is fine, the start of the description is enough, as in Hyprland).

- Monitor n gets the workspace ids `(n-1)*100+1` to `(n-1)*100+50`, every one with a workspace rule binding it to that monitor, so a new workspace never lands on the focused monitor instead; a monitor that is not connected gets nothing.
- `default` is the position in the block the monitor lands on when it has nothing to remember (21: the first monitor's 21, the second's 121); it sits mid-block so scrolling can grow below it.
- `names` go to the default and the ids after it (`["web", "ide"]` on the second monitor: 121 "web", 122 "ide"), targets for your autostart's window moves; they must be unique (Quickshell matches workspaces by name), a repeated one is dropped.
- `namesBefore` go to the ids right below the default, in id order, so the last one is the default's neighbour one Super+wheel-up away (`["notes"]` with the default 10: 9 "notes"); what does not fit above the block's first id is dropped from the start of the list.
- `persistent` keeps the default workspace when empty, `keep` (names from either list) keeps those (a `persistent` workspace rule, exempt from going back to the default, taken for `first_free`).
- `place <class> on <name>` in the autostart list (`hypr/drift/autostart.lua`, through `ws.id`) resolves both lists to the same ids.

`toWindows` (true): when the last window of a listed monitor's visible workspace closes, the monitor goes to its workspace with the window used last (Hyprland's focus history; the block's own workspaces only, never a special one), the default and kept ones too, so closing one app shows the next instead of an empty workspace (Landing); with no other windows in the block it falls to `backToDefault`.

`backToDefault` (true): when the last window of a listed monitor's visible workspace closes (and `toWindows` found nothing or is off), the monitor goes to its `default` (a `window.close` handler looks 300 ms later, since the closing window still counts at that moment; by then gone elsewhere or windows left: nothing), and Hyprland removes the empty one; the default and persistent workspaces stay, and a monitor without the focus gets its default while the focus stays where it is.

`startMonitor` and `startWorkspace` (both `""`): "Monitor at login" and "Workspace at login" (under Advanced), where the focus goes once at Hyprland's start (never at a reload, which has no `hyprland.start`), after `autostart.lua`'s start handler; the monitor is a description like a listed monitor's, the workspace a name from the blocks (resolved to its id), an id, or else Hyprland's `name:`; if that monitor (or the one the workspace's block is bound to) is not connected yet, it waits up to 30 s for it. It works without monitors listed too.

### The page

The page lists the connected monitors (from Hyprland, shown by model) with a switch "own workspace block" each, and the listed monitors in an order that can be changed (it decides the ids), each titled by its model (a monitor not connected: the model read from its description, without maker and serial), with the default as its workspace id (121; stored as the position, 21), names before the default, names, names kept when empty (a repeated, misplaced or unknown name is flagged), "keep the default workspace"; a listed monitor that is not connected stays listed and is marked; it also has "Go here at login" (a monitor from the list, a workspace field) "Go to the monitor's other windows when the last window closes", "Back to the default when the last window closes", and the three key toggles (which monitors each swap key swaps) and a note when scrolling is on while focus does not follow the mouse. It runs `drift apply --reload` after a change.

## Keys

`scroll` (true): Super+wheel goes to the next/previous workspace of the focused monitor without wrapping (`m~N`), past the last or first one it makes a new one, and stops at the block's edge; Super+Ctrl+wheel takes the window along. Needs focus to follow the mouse to act on the monitor under the pointer.

`keys` (true): Super+Page_Down / Page_Up step like the wheel (`ws_step`), Super+Ctrl+Page_Down / Page_Up take the window along; Super+1…9 go to the Nth workspace of the focused monitor's block counted from its `default` (Super+1 = the default, the names follow, nothing past the block's edge), Super+Shift+1…9 move the window there.

A key you bind yourself wins, before or after `require("drift")`: Hyprland keeps every `hl.bind` of a key and runs all of them in order (a second bind does not replace the first), and its Lua API cannot list binds, so these go through `drift.bind_free` (`hypr/drift/core.lua`, the same list and call as every other Drift key, `drift.free_keys`): bound only after the config has loaded, and only the keys no bind outside a submap already has and you did not `hl.unbind` (no readable list: none).

`swapKeys` (true): Super+A / S / D swap the windows of monitors 1 and 2 / 1 and 3 / 2 and 3 (each keeps its workspace), each bound only while both its monitors are connected (one monitor, no swap key; a monitor that comes or goes binds or unbinds its keys).

With no monitors listed there are no blocks (Hyprland's own workspaces; `drift.launch_workspace` goes to the first id above the current one that no workspace has, so the launcher's "Open apps on an empty workspace" works on a fresh install; the other hooks in `drift.lua` do nothing), but the wheel and the keys still work: Super+wheel and Super+Page_Down / Page_Up through Hyprland's `r+1` / `r-1` (the focused monitor's next or previous id, empty ones too, skipping ids another monitor has, never wrapping), Super+1…9 and Super+Shift+1…9 on the plain ids 1…9; the swap keys need listed monitors. A fresh install so has the README's workspace keys. Your own definitions after the include win, as with every key.

## Files and units

The block's numbers (50 ids, 100 apart, the default 21) are set in `workspaces.js` only; `apply.py` reads them and writes them into `workspaces-settings.lua` for `workspaces.lua`.

## Programs

`drift.launch_workspace(name)` moves the monitor to the id above its highest workspace when the current one has windows, and back when the app's window lands elsewhere or none comes in 10 s; `drift.switcher_empty(name)` does the same for a lone window and goes to the previous workspace from an empty one.

For your own config the module returns three functions (`local ws = require("drift.workspaces")`, after `require("drift")`); a monitor is a monitor object, a connector name (`"DP-1"`), `desc:` and the start of a description (a listed monitor that is not connected still has its block) or nil for the focused one, and each returns nil without a block:

- `ws.block(monitor)` → `{ first, default, last, desc }`;
- `ws.first_free(monitor)` → the lowest id of the block from the `default` upward, then below it, that no workspace with windows and no kept one (`persistent`, `keep`) has (an empty one counts as free), so a fresh workspace of a monitor is two calls: `hl.dispatch(hl.dsp.window.move({ window = w, workspace = tostring(ws.first_free("desc:…")), follow = false }))` in a `window.open` handler, and the block's rules put it on that monitor;
- `ws.step(n)` → the id Super+wheel goes to from the focused monitor's workspace (1 next, -1 previous; nil at the block's edge), for a key of your own: `hl.bind("SUPER + U", function() local id = ws.step(-1) if id then hl.dispatch(hl.dsp.focus({ workspace = tostring(id) })) end end)`.

## Decisions

One list with the default's position in it was the other way; two lists leave `names` and every id it gives as they were, so no migration.
