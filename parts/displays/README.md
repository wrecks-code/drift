# Displays

Reference for `parts/displays/` and `bin/drift-displays`.

The page changes resolution, refresh rate, scale, rotation, VRR, colour and colour depth per monitor, places one at a side of another (left of, right of, above, below), mirrors one by the other's description and switches one off or on, all through `drift-displays try <description> <key> <value>`: it applies the rule with `hyprctl eval`, goes back after 10 s unless `drift-displays keep` comes, and only then writes the changed monitors to `monitors.lua` (matched by `desc:`; comments, other monitors and keys it does not know stay).

## Settings

It runs in its own scope, so closing Settings can't end the countdown.

Colour, depth and VRR come from the saved rule before the live value, and no change starts while a game or a fullscreen window is on screen, so an automatic HDR is never saved.

Monitors that hang together edge to edge move along when one grows, shrinks, turns, goes or gets a new neighbour; a change that would cover another monitor is refused.

It never switches off the last monitor that is on or one that another mirrors, and every rule it applies says `disabled` and `mirror` outright, because `hl.monitor` merges into an earlier rule for the same output.

The page draws the arrangement to scale, and a monitor is dragged there (`Arrange.qml`): it snaps to an edge of another (in line with its edge within 12 px), the arrow keys move the picked one to the next place that way, and "Try" sends the whole arrangement as `drift-displays try <description> layout <{"description": [x, y], …}>` with the same 10 s way back; an arrangement with a gap or an overlap says why and cannot be tried, and `drift-displays` refuses it too (a corner is no edge).

Under Monitors each monitor is a row (its position and model) that folds open to its settings, one at a time: picking a monitor, by its row or in the arrangement, opens its fold, and its row shuts it. A search hit or `drift settings displays <row>` on one of those rows opens the picked monitor's fold (`unfoldFor`, read by the settings app's `reveal`).

### Display profiles

A profile is the arrangement for one set of monitors: a rule (mode, position, scale, rotation, colour, depth, VRR, on/off, mirror) for each monitor of the set, the set and the rules keyed by description (`desc:`, a dock that renames DP-6 to DP-10 changes nothing; a monitor without a description, a headless or virtual output, by its connector).

- **Saved:** a change kept on the page (`drift-displays keep`) is saved into the profile in use, with every monitor of the set as it is now; a closed nwg-displays (Arrange displays) saves what it left on screen the same way. Only the set's own profile (name `""`, "Standard" on the page) is also written to `monitors.lua`. "Save" (`drift-displays save`) saves what the monitors show now without a change, "New profile" (`drift-displays save <name>`) under a name.
- **Applied:** `hypr/drift/displays.lua` runs `drift-displays apply` 0.5 s after a monitor comes (one run for a burst, a dock brings several) and 3 s after one goes (not for one that was dark when it dropped off, a dock's MST monitors do that, nor for an internal screen, the lid's). `apply` finds the profile of the monitors there are now and sends only the rules of monitors that do not run what it says (mode, position, scale, rotation, on/off, mirror), so the add and remove its own change causes ends there. A monitor the profile has no rule for keeps its `monitors.lua` rule; with neither it is left alone.
- It never switches every monitor off, and leaves the outputs a closed lid turned off (`$XDG_RUNTIME_DIR/drift-lid.lua`) to the lid. `apply` waits for a change that waits for its answer (up to the countdown and 5 s more) and applies nothing while nwg-displays is open (`$XDG_RUNTIME_DIR/drift/displays/arranging`, its pid). An internal screen that is off with no rule anywhere (the lid let go of it) comes on as it last ran.
- **Named profiles** for the same set: "Laptop only" is built in for a laptop with other monitors (the laptop's screen as its own profile has it, at the top left; the others off), more are made with "New profile". `drift-displays profile <name>` switches with the same 10 s way back as any change; kept, it stays chosen for this set of monitors until another is (`~/.local/state/drift/displays/chosen.json`, one entry per set): a KVM switch that hands the monitors to another computer makes the laptop see them go and come, and a login while that computer has them must not turn them on. A change kept while one is in use goes into it. "Remove" (`drift-displays forget <name>`) goes back to Standard when it was in use.
- **Shown for a while:** `drift-displays use <name>` puts a profile into effect with no countdown and without choosing it (Game Streaming, while a client is connected, [parts/streaming](../streaming/README.md)); it keeps the rules the monitors ran before in `$XDG_RUNTIME_DIR/drift/displays/used.json`, and `drift-displays unuse` sends them back (a monitor without any saved rule too). When other monitors are there by then, `unuse` is an `apply`; an `apply` in between (a monitor the profile switches off counts as one that goes) keeps showing it while the same monitors are plugged in, and applies the chosen profile when others are, or once a profile or a change was kept by hand.
- **The lid:** `lid.lua` turns the internal screen on as it was when the lid opens (or when the last external screen goes while it is closed), then asks for `drift-displays apply` the same way a monitor that comes does, so the profile of the screens there are now has the last word.

## Keys

**Switched without the page:** `Super+Shift+P` (`displays.lua`, a key you bind yourself wins) and the Quick Settings tile "Displays" (off by default; it shows the profile in use, `drift-displays profiles`) run `drift-displays next`: the next profile of these monitors, with the same countdown, and a notification with Keep and Revert (`notify-send --wait`); dismissed, the countdown decides.

## Files and units

All profiles are in one file, `~/.config/drift/display-profiles.json`: `{"profiles": [{"monitors": [descriptions, sorted], "name": "", "rules": {description: {key: value}}}]}`.

**A reload keeps it:** `apply` and every kept change write the rules in effect to `$XDG_RUNTIME_DIR/drift/displays/current.lua`; `displays.lua` loads it (by `loadfile`, so writing it reloads nothing) after `monitors.lua`, so a config reload does not bring back `monitors.lua`'s arrangement for another set or switch "Laptop only"'s monitors on.

Hyprland reloads on its own when a required file changes. The module loads the file, so its rules sit on top of those set before the include.

A rule in a file that runs after it (the user's `custom.lua`) wins again at the next reload: `drift-displays state` follows the `require`s from `hyprland.lua` without running them and names, per monitor, the later file whose rule names it by `desc:` or connector (a catch-all `output = ""` never beats a named rule); the page shows one line at that monitor and `drift doctor` warns once. Drift never edits that file.

## Programs

"Arrange displays" opens `nwg-displays` (for what goes beyond that) through `drift-displays` without arguments, which sets its `use-desc` and makes sure `monitors.lua` has content (its revert only restores a file that had some).

An nwg-displays before 0.4.3 (Ubuntu 26.04 ships 0.3.26) writes only `monitors.conf`, which Drift does not load: `drift-displays can-arrange` says so, the page hides the row and shows that one line instead, and `drift-displays` refuses to open it (`drift deps` prints how to build a newer one).

## Decisions

**Workspaces follow:** Hyprland moves the workspaces of a monitor that goes off or away to another one, and back when it returns under the same connector name (checked in a nested 0.56.2 with headless outputs). Under a new name they stayed, so `workspaces.lua` moves a block's workspaces home when its monitor is added (Workspaces' monitors, by description).
