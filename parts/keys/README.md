# Keys

Reference for `parts/keys/` (settings id `driftKeys`), `hypr/drift/keys.lua` and `drift keys` (`bin/drift_lib/keys.py`).

## Settings

### The page

Settings → Keys (Super+F1 opens it) lists every key Hyprland has now, from `drift keys --json`: one row per function, its name on the left (the description; for a line of your own Lua without one, the line in words, short: `focus({ workspace = "e+1" })` is "Focus the next workspace", `run /usr/bin/ghostty -e btop` is "Run ghostty"), its keys on the right as keycaps (`KeyCaps.qml`: Super + Shift + S as three caps, a second key of the same function after "or").

The keys take a bit under half the row (up to 65% where a key needs it): one key per line, right-aligned, "or" in front of the second and later ones; only a key wider than that breaks, after a "+"; the name wraps in the rest, and where a key comes from stays one line ("binds.lua:46 and 3 more").

Keys your config binds where no line names them (a loop) share one row, "Unnamed keys".

Rows sit under categories (Panels, Windows, Workspaces, Apps, Media, Screenshots, Session, Laptop, Other): Drift's keys by the group they were bound under, yours (added here or in your own Lua) by a guess from what they do (`keys.js` `category`), "Other" where none fits.

The search goes over the function, the keys, what a key does and where it comes from.

A key bound more than once is marked (Hyprland runs every bind of a key).

Binds whose description starts with `internal:` and binds in a submap are not listed.

- **Drift's keys**: a click on the row opens the editor on that key, and saving puts the new action on it (the page's key takes the key from Drift).
- **Keys added here**: a click changes them, the bin removes them (two clicks).
- **Keys in your own Lua** (`hyprland.lua` and what it requires, Drift's files left out) show their file and line (and the dispatcher as written, when the line has a description); they are changed there, never by the page. A key bound where no line names it (a loop, `hyprctl keyword`) is listed as yours without a line.

The editor: the key is pressed into a box (Super, Ctrl, Alt, Shift can be held or switched on: a key Hyprland already has never reaches the window, and a bare Super tap opens the launcher); what it does is one of `keys.js` `actions` (an installed app, an app's shortcut, a command, a Drift panel, a window action, a workspace, or nothing: only frees the key); a description (empty: one from the action, made where the key is written, so it follows the action after an edit; only a typed one is stored).

Before saving it names what the key meets: Drift's key (replaced), a line in your config (both run), another key of the page (replaced).

The number row is recorded by its keycode, so Super+Shift+7 stays `SUPER + SHIFT + 7` on a German layout; punctuation typed with Shift becomes `code:<n>`, since Hyprland matches the key without its modifiers.

### Where the keys live

`binds` (default `[]`): `[{"key": "SUPER + SHIFT + B", "action": "app", "arg": "firefox", "description": "Browser"}]`; `description` is what the user typed, `""` for none: `apply.py` `describe` then writes what the key does (an app by its desktop entry's Name), the same words as `keys.js` `describe`.

A key saved by an older version stored that text; the editor reads it back as empty (`keys.js` `typed`).

`drift apply` (`apply.py`) checks each entry (a key Hyprland can bind, a known action, its argument: a desktop id, a command line, a workspace id or name), writes them in one spelling to `~/.config/drift/keys-settings.lua`, and leaves out a bad one with a WARN; the page runs `drift apply --reload` after every change, and Hyprland reloads by itself when the file changes.

`hypr/drift/keys.lua`, the last module `hypr/drift.lua` requires, `hl.unbind`s each key and binds the page's action: Drift's own bind of the key goes, and a Drift key that waits for a free key (`drift.bind_free`) stays free.

Your own files are never written; a key bound there too runs both.

## Keys

### App shortcuts

Apps register global shortcuts through the portal (xdg-desktop-portal-hyprland's GlobalShortcuts): push-to-talk in a voice app, a recorder's start and stop.

"Does → App → App shortcut" lists the ones `hyprctl globalshortcuts -j` has now (read each time the action is picked: an app registers its own when it starts), by the description the app gave; Drift's own (`drift<part>:…`) are left out, they are the Drift actions.

The key is stored with `action: "appShortcut"` and `arg: "<app id>:<id>"`; `hypr/drift/keys.lua` binds `hl.dsp.global(arg)` on the press and again with `release = true` (description `internal: …`, so the list shows the key once): the app hears Activated and Deactivated, so a key held down talks and letting go stops.

An app that only wants the press ignores the second.

An empty description is the app's own (`apply.py` asks `hyprctl globalshortcuts -j`), else "<app id> shortcut <id>".

A shortcut of an app that is not running does nothing until the app registers it again.

## Programs

### `drift keys` and Drift's key list

`hyprctl binds -j` is what is bound, but every Lua bind reads `__lua` there and Hyprland 0.56 lists a keycode bind (`code:172`) with an empty key, so the source is matched: the page's keys by key and description; Drift's by `drift-keys.json`; lines of your Lua by key (as many binds of a key as lines name it are yours; the rest with Drift's words are Drift's).

`drift-keys.json` and the key table in [KEYS.md](../../docs/KEYS.md) are generated by `drift docs` (`keys.py` loads `hypr/drift/` against `tests/unit/hypr_mock.lua` with every part on, the window and workspace keys on, three monitors listed and a lid that locks); `drift lint` fails while either differs from the module or a Drift key has no description.

The group is the `drift.section("…")` a key was bound under (`hypr/drift/core.lua`; nothing in Hyprland reads it).
