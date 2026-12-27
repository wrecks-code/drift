# Default Apps

Reference for `parts/defaultApps/`.

## Settings

The part has no settings of its own (`defaults.js` is empty).

## Files and units

The system's files are the truth, and `parts/defaultApps/drift-default-apps` (linked as `~/.local/bin/drift-default-apps`, from `files` in `part.json`) reads and writes them each time the page opens.

**What it writes**

- Every kind except the terminal and the system monitor: the `[Default Applications]` group of `~/.config/mimeapps.list`, one line per MIME type the kind stands for. Other lines stay as they are. A `hyprland-mimeapps.list` in the same folder is read first by everyone, so a type it already names is changed there too.
- Terminal: `~/.config/xdg-terminals.list` (`xdg-terminal-exec`, listed in `needs`). GLib runs `Terminal=true` apps through it, so the launcher and the dock follow the choice.
- System monitor: has no MIME type, so its choice is one line in `~/.config/drift/system-monitor`. Apps with the `Monitor` category are offered; Mission Center is the fallback while none is chosen.

`KINDS` in the tool lists each kind, its MIME types, the types always written and the desktop category that also makes an app a candidate. An app is offered when it claims one of the always-written types; an editor that opens `text/html` is no browser.

**Who reads it**

- `hypr/drift/env.lua` sets `$TERMINAL` from `drift-default-apps terminal-command`.
- `hypr/drift/binds.lua` runs Super+E through `file-manager` (one of the basic window keys, see [HYPRLAND.md → Hyprland config](../../docs/HYPRLAND.md#hyprland-config)).
- `kit/launch/SystemMonitor.qml` opens the `system-monitor` app from the stats popouts.
- `kit/services/Calendar.qml` opens the `calendar` app from its Calendar button; its page links here.

## Programs

`drift-default-apps list` gives the page its data as JSON; `set KIND APP_ID` writes a choice. The page (`Settings.qml`) runs both through `Process`.

## Tests

**Tests:** `tests/unit/test_default_apps.py` runs the tool in a sandbox home with fake apps; the `settingsapp` suite (`tests/qml/settingsapp/shell.qml`, `defaultAppsShown`) checks the page against the tool on a temp home.
