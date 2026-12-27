# Autostart

Reference for `parts/autostart/` and `parts/autostart/drift-autostart`.

## Settings

What a user comes for: "open this app when I log in", "stop opening that one", "open it on the other monitor".

- **Apps** is one list by name: the lines of the list file and the installed apps' own autostart entries. An installed entry has only its switch (`installedOn`, `installedOff`: what differs from its default); those that were off when the page opened are behind "Show … more that are off".
- **Add app** lists the installed apps; one click adds the app and picks its waits (`waitsFor`): notifications for every app (30 s at most), the network for browsers, mail, chat and other network apps, the tray for chat and file transfer apps and for one that starts hidden. An app that brings its own entry has that switched on instead of getting a second line. Apps in the list already are left out.
- **An app of the list file** opens to one question, "Opens on" (a monitor, or "Focused monitor"); its waits, delay, name, window class and command are under Advanced there. Every change is written at once with one `drift-autostart edit`; waits the page has no control for stay and are named. The window class comes from the line, else from the installed app, else from the program (`classOf`); a line that runs a script has no "Opens on".
- **Advanced** holds the user's own systemd units and what `custom.lua` starts.
- **Bring back open apps** (`pickUp`: off, ask, always; off by default): [below](#bring-back-open-apps).
- Changes run one after the other (`queue`), so two quick clicks both land.

## Files and units

- The list is `~/.config/drift/autostart`, one app a line: `on | name | waits | command` (waits: `notifications` (`gdbus wait`, 30 s at most: Chromium, Electron and Firefox look for a notification server once at their start and otherwise draw their own as windows), `network` (`nm-online -t 60`, a bounded ping where NetworkManager is missing), `tray`, `monitor <name>`, `window <class>`, `delay <s>`; after a wait's limit the app starts anyway.
- Among them `screen <class> on <monitor>` (the monitor's description, or its start, as `hyprctl monitors` shows it) sends the app's first window to a workspace of its own on that monitor, without focus: the first free id of its block (drift · Workspaces), else the lowest id no workspace has, and the workspace is then moved to that monitor.
- The entry waits for that monitor first (60 s at most); one that is not connected leaves the window where it opens.
- The older `place <class> on <workspace>` (a drift · Workspaces name or an id) still works, and the page keeps it until a monitor is picked; it no longer offers it.
- `hypr/drift/autostart.lua` reads the list at config load and moves a window on `window.open` only in the first 180 s after the login (a stamp per Hyprland instance in `$XDG_RUNTIME_DIR`, written once, so a `hyprctl reload` keeps it; a first window started by hand later opens where you are) and only while it is the only one of its class, so popups and later windows stay where they open (`[workspace N silent]` misses Chromium and Electron, whose window comes from another process; a `workspace` window rule would catch every later window)).

The page switches the user's own systemd units (files in `~/.config/systemd/user`) with enable/disable, from the next login; `disable` would also delete the link `drift install` made, so the script puts it back.

### Bring back open apps

After a login the apps that were open come back, each on its monitor and workspace. Two halves, both off with the setting (no handler, no process, the list deleted):

- **Recording:** `hypr/drift/pickup.lua` hears windows open, close and move, and 5 s later, if something changed, runs `drift-autostart record` once. `pickup.py` finds each window's desktop entry (the dock's rules: class, then between two profiles of one program the options in the command line) and writes `~/.local/state/drift/autostart/open-apps.json` in one step, flushed to disk (mode 600): entry id, class, monitor description, workspace, order. No titles, documents or command lines. Nothing stays running.
- **Left out:** games and launchers (`drift.games`, category Game), special workspaces, apps without a visible desktop entry, Drift's own windows, one-off tools (categories Settings, PackageManager, Viewer, Calculator …), terminals running anything but a shell when the list was written, dialogs beside an app's window.
- **It keeps the full list** in the first 3 minutes after a login or until every app is back (a freeze then loses nothing), while logind prepares a shutdown or the session target is stopping, and for 150 s after the power menu's Log out asked the windows to close.
- **At login** `drift-autostart pick-up` leaves out what the login starts itself (the list, installed entries, your services, `hl.exec_cmd("…")` in custom.lua); an app of the list without a place of its own is still put where it was. It waits for notifications, the network where an app needs it, and 20 s at most for a monitor of before, then starts the apps one after the other, those in sight first, each when the one before has its window (12 s at most). An app gets a second start only when it did not open its other windows itself.
- **Placing:** the window goes to its workspace without focus. An id another monitor uses now, or a monitor that is not connected (then the focused one): a free workspace, the same for windows that shared one. A monitor that shows an empty workspace then shows the one it did.
- **Ask:** one notification with a button; it works for an hour.

`drift-autostart pick-up --print` shows what it would start. An app comes back empty or with what it restores itself. Two profiles that share one process (`--profile-directory=`) can't be told apart.

## Programs

`drift-autostart --help` has the rest.

## Tests

Its logic is `autostart.js` (tests/unit/autostart.test.mjs); the helper, with a made-up file written by hand that has to survive every action, is in tests/unit/test_autostart.py; bringing apps back in tests/unit/test_pickup.py, test_hypr.py and, over a killed Hyprland, `tests/showcase/make.sh --check pick_up`; the page itself in `drift test settingsapp`.
