# Games

Reference for `parts/games/` (settings id `driftGames`).

(settings id `driftGames`; `parts/games/`: `defaults.js`, `apply.py`, the page `Settings.qml` "Games" under Settings → Tools & Games, with Game Streaming on it).

## Settings

`enabled` (false): while off, `hypr/drift/games.lua` adds no rule, key or handler, so a machine without games gets the same Hyprland config as without the module; the page runs `drift apply --reload` after a change.

Switched on (each on unless switched off; the page shows them only while `enabled` is on): `ownWorkspace` (true): a game's first window (`window.open`, `games.is_game`) goes silently to a fresh workspace of the game monitor (drift · Workspaces' `first_free` of its block; without a block the next id above the monitor's highest that nothing has), the workspace is moved to that monitor (Hyprland makes a new one on the window's monitor) and focused, the window set fullscreen and checked again after 5 s (games that size their own window end up floating); a later window of the same pid joins it without focus; a window rule gives `steam_app_<digits>` / `steam_app_default` windows (not untitled, not `Setup…`/`…InstallShield…`) the monitor, fullscreen and `suppress_event = fullscreen` from the start.

Going back when the game quits is drift · Workspaces' `backToDefault`.

A launcher window (`games.is_launcher`) is set windowed and goes to the one workspace the other launcher windows are on (found, not stored: survives a reload), a fresh one when there is none; a floating one (its tray menu) stays where it opens.

A Wine helper window (`games.is_wine_helper`) is set windowed and the game on its workspace gets fullscreen back.

`steamWorkspace` (true): every window of class `steam` but the toasts goes to the workspace another Steam window is on, else a fresh one on the game monitor (focused), so a game started from Steam gets one of its own; a rule maps it on that monitor from the start (splash, then main window) and floats everything but `Steam` and `Steam Big Picture Mode`; the toasts are `rules.lua`'s.

`monitor` (`""`): the start of a monitor's description, `""` or not connected = the focused monitor.

- `wineTray` (true): `xembedsniproxy` runs as `drift-xembedsniproxy.service` (restarts, `drift doctor` sees it, a failure shows): `drift apply` writes `~/.config/drift/wine-tray` while `enabled` and `wineTray` are on (the unit's condition) and starts or stops the unit at once, so switching it needs no new login;
- its program `drift-wine-tray` waits for the tray watcher (`bin/drift_lib/tray.sh`, the same wait as drift-autostart's) and XWayland's socket, 60 s at most each, and ends at once when one runs already (a KDE session's own) or xembedsniproxy is missing;
- its windows float on `special:tray silent`, never focusable, transparent, no shadow, border or animation, tag `drift-skip`;
- `special:tray` is closed whenever it shows;
- a container moved out (`window.move_to_workspace`, `window.update_rules`, and a 2 s sweep for moves without an event) goes back, waiting while a Wine menu is open (moving it takes the focus, and some menus close on that);
- a non-consuming Mouse 1/2 bind closes every Wine menu (`games.wine_menu`: an untitled floating window of a `steam_app_*` class) the click is outside of.

`focusedGameFirst` (false): while a game's window has the focus, its systemd units get CPUWeight 1000 instead of the default 100, so builds, tests and everything else under `app.slice` yield to it when the CPU is full; otherwise nothing changes. When the focus goes to anything else (a launcher, the empty workspace) or the game quits, they get back what they had.

- `hypr/drift/games.lua` looks at `window.active` and `window.class`, takes the units from `/proc/<pid>/cgroup` (`games.units`) and writes them to `$XDG_RUNTIME_DIR/drift-games-want`; only when they change it starts `drift-game-share`, which calls `systemctl --user set-property --runtime`. No polling, nothing that waits in Hyprland.
- The units are every level from below `app.slice` to the game's own scope or service, because a weight counts only among siblings. A game that shares its unit with its launcher (Steam) raises both. A game outside `app.slice`, or in the compositor's own unit, is left alone.
- `drift-games-raised` notes what each unit had. A reload of Hyprland keeps the share, a crash or switching it off gives it back at the next load. A weight of 1000 or more, `idle`, or one changed meanwhile stays as it is.
- A slice that was raised keeps an empty `50-CPUWeight.conf` in `$XDG_RUNTIME_DIR/systemd/user.control` until logout: that is how systemd takes a value back.
- It does nothing against work outside the user's `app.slice`: Docker containers and system services, a build in an SSH login. Nor for a game that is not limited by the CPU.
- An app the game needs beside it, a voice chat for example, yields too; the sound server doesn't (`session.slice`).

The handlers call the detection through the module table, so your config can widen or narrow it after `require("drift")` by replacing `games.is_game` (or `is_launcher`, `wine_menu`) with a function that calls the old one; a game's or tool's own titles (a launcher's titled tray menu, a tool that runs under Steam) belong there.

## Programs

The detection, on or off, for the game handling and for your own config (`local games = require("drift.games")`): `games.is_game(w)` (a window or `{ class, title, pid }`) is true, with why (`"class"`, `"steam"`), when the class is `steam_app_<digits>` or `steam_app_default` (Proton, Lutris/umu) or the process has a non-empty `SteamAppId` in `/proc/<pid>/environ` (native Steam games keep their own class); never when `games.not_a_game(w)` says `"title"` (a title starting with `Setup` or containing `InstallShield`) or `"program"`: `/proc/<pid>/cmdline`, lower case and as a whole (Wine rewrites it to the Windows command line), runs one of `games.LAUNCHERS` (battle.net.exe, battle.net launcher.exe, battle.net helper.exe, agent.exe, blizzarderror.exe, epicgameslauncher.exe, epicwebhelper.exe, upc.exe, ubisoftconnect.exe, uplaywebcore.exe) or `games.WINE_HELPERS` (explorer.exe, services.exe, winedevice.exe, rundll32.exe, conhost.exe) as its own path component.

`drift doctor` warns while it is on and `xembedsniproxy` is missing (Arch and Ubuntu: `plasma-workspace`; on Ubuntu that pulls in much of KDE).

## Tests

Detection tests: `tests/unit/test_games.py` (a fake `/proc`).

Tests: `tests/unit/test_games.py` (FocusedGameFirst: which units, when the helper runs; GameShare: `drift-game-share` against a stand-in `systemctl`; Handling: the mock's monitors, workspaces and windows), `tests/unit/test_programs_needed.py` (`xembedsniproxy` needed only while the module and its tray switch are on).

## Decisions

What works for every game belongs here; what names one game or tool (its window titles, a tracker) stays in the user's own config.

No I/O weight: `io.weight` works only with BFQ or `io.cost`; NVMe drives usually run without either.

Why ten times the default (2026-12, 7.4 kernel, 16 cores, 32 threads; a stand-in for a game: one thread, 4 ms of CPU a frame at 144 Hz, no graphics; weight 100 against 1000, in turn, medians):

| Beside it | Frames a second | Slowest 1 % | Late frames |
|---|---|---|---|
| builds and tests on all threads, load about 115, not pinned | 140 → 144 | 79 → 106 | 14 to 20 % → about 1 % |
| pinned to 2 threads with one app of 8 busy threads | 87 → 143 | 58 → 86 | 99 → 5 % |
| pinned to 2 threads with four such apps | 19 → 121 | 12 → 63 | 100 → 100 % |

On the whole machine the gain is small on average and shows in the stutter; the pinned rows are the worst case. No real game was measured. 5000 gained clearly more only in the last row and would leave a voice chat beside a game that fills every thread less.
