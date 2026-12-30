# Developing Drift

How the repo is laid out, how its processes and parts fit together, the commands, the hooks and the gotchas. **How things must be built is in [STANDARDS.md](STANDARDS.md)**; read it before adding or changing a part. How work runs (issues, lanes, the daily run) is [PROCESS.md](PROCESS.md). Installing Drift on a machine is [INSTALL.md](INSTALL.md). Each part's own reference is in `parts/<id>/README.md` ([list](PARTS.md#reference-per-part)); what the surfaces hold in memory is [MEMORY.md](MEMORY.md).

## Pages

| Page | What it holds |
|---|---|
| [PARTS.md](PARTS.md) | the parts table, a part's folder, on and off per machine, each part's README, signals between parts |
| [SETTINGS.md](SETTINGS.md) | settings: where they live, reading, writing, migrations; host settings |
| [INSTALL.md](INSTALL.md) | what each install step does, optional steps, uninstalling |
| [KEYS.md](KEYS.md) | the default keys (`drift docs`), binding your own |
| [HYPRLAND.md](HYPRLAND.md) | the Hyprland module `hypr/drift/`, generated files, keys |
| [CLI.md](CLI.md) | every `drift` command |
| [TESTING.md](TESTING.md) | git hooks, the push gate, suites, nested sessions |
| [NETWORK.md](NETWORK.md) | every request Drift makes: to whom, when, what is sent, how to switch it off |
| [HELP.md](HELP.md) | when something is wrong: by what one sees, and the ways back |
| [GOTCHAS.md](GOTCHAS.md) | gotchas and known quirks |
| [KIT.md](KIT.md) | the kit's building blocks: what to use for what (part of the standards) |
| [KIT-BAR.md](KIT-BAR.md) | the same for bar widgets and their popouts |
| [STANDARDS.md](STANDARDS.md) | how things must be built |
| [STANDARDS-SETTINGS.md](STANDARDS-SETTINGS.md) | the standards for a settings page and its keys |
| [WIDGETS.md](WIDGETS.md) | bar widgets: the contract, drop-ins |
| [PROCESS.md](PROCESS.md) | how work runs |
| [MEMORY.md](MEMORY.md) | what the surfaces hold in memory |

## Layout

```
drift/
├── parts/<id>/          one folder per part: part.json (what it is, what it installs), defaults.js, Settings.qml,
│                        Widget.qml for a bar widget, README.md for its reference, its own QML, JS and programs;
│                        style/ is the core ([Parts](PARTS.md#parts))
├── kit/                 shared code, linked into every surface as kit/
│   ├── DriftPage.qml, Drift*.qml  settings page base + rows (DriftCard, DriftToggle, DriftSlider, …)
│   ├── motion/                  motion engine: motion.js, Appear, DriftReveal, LaunchPulse, KeepAlive
│   ├── qs/                      settings reader (settings.js) + Quickshell side (DriftSettings, DriftSession for runtime state, Parts and UserWidgets (the registry and the drop-ins), SurfaceState + Overlay (a surface's open/close and its window), Colours, Sizes + scale.js, DriftNav, AppLookup, ProcPaths, DriftShadow, HyprQuery + HyprIpc + hypr.js: Hyprland's request socket, no process), look.js (the keys a bar widget draws with)
│   ├── services/                one singleton per system domain (Audio, Network, Traffic, SystemLoad, Procs, Weather, …), ref-counted with ServiceRef (RefCounted: modules); Watch (a long-running watcher that comes back), AgentProcess (drift-nm-agent, drift-bt-agent)
│   ├── launch/                  Launch.app(): start apps in their own scope, a failed start notifies
│   └── bar/                     host-free bar pieces: BarText, RingGauge, MeterBar, ProcList (popout app rows), DriveScan + drives.js (mounted drives), draw.js, dwell.js, layout.js, units.js
├── surfaces/<name>/     Quickshell configs (launcher, dock, overview, switcher, osd, bar, notifications, settings, clipboard, power,
│                        polkit), installed as ~/.config/quickshell/<name>; each links kit/ and parts/, nothing else. bar: bar/ (strip,
│                        slot, the popout card, tray, workspaces), notifications/ (the bell's list, NotifLink), imported as
│                        qs.bar, qs.notifications; a widget's popout lives in its part
├── hypr/drift.lua       Drift's Hyprland module ([Hyprland config](HYPRLAND.md#hyprland-config)); its parts in hypr/drift/
├── deps.json            every external program Drift needs, with the Arch and Ubuntu package (`drift deps`); who needs it: the parts' `needs`
├── theming/             the fixed colours: the palette `drift theme` generates the apps' files from ([parts/style](../parts/style/README.md))
├── systemd/             user units, linked into ~/.config/systemd/user/ (drift-session.target: started by drift-session)
├── config/              config files of maintained tools: hyprlock.conf (linked into ~/.config/drift/), hyprland-portals.conf (written once by `drift install`)
├── session/             the optional "Hyprland (Drift)" login entry (installed by hand) and the greeter's start script ([parts/session](../parts/session/README.md));
│                        try/: what runs in the window of `drift try` (its home and config, the stand-ins for systemctl and the like)
├── bin/                 only the programs the core and several parts share (one that only one part needs lives in that part, `helpers`):
│   │                    drift (this tool, linked as ~/.local/bin/drift), drift-session (the session), drift-lock (idle, the lid, the power menu, the keys),
│   │                    drift-displays (Displays, Quick Settings, Game Streaming, hypr/drift), drift-wallpaper (Wallpaper, the desktop, the overview, Quick Settings),
│   │                    drift-screenshot and drift-record (Screenshots, the bar's privacy pill, Quick Settings), drift-rescue (the rescue key: frees the keyboard from a hung surface)
│   └── drift_lib/               the tool's code; bin/drift is only the usage text and command dispatch
│       ├── common, paths, luastring       output + counters, running commands; repo and install locations; Lua string literals
│       ├── deny                           words that must not leave this machine: `drift deny`, `drift gh`, the hooks, lint
│       ├── helpers, monitor_rules         what the bin/ helpers share with the tool (the one atomic write `write_atomic`, the usage answer, whether the config loads Drift, the processes, Hyprland's sockets); which monitor rules of the Hyprland config win (drift-displays, doctor)
│       ├── partlua                        ~/.config/drift/parts.lua: the parts' `keys` and `layers` for hypr/drift (`drift apply`, `drift install`)
│       ├── registry, docs, declared       parts/*/part.json and what follows from it; the generated tables, `drift parts`; the keys a part declares (`settings`: label, range, options)
│       ├── lint, lint_docs, lint_helpers, lint_ipc, lint_network, lint_notice, lint_programs, lint_surfaces, testing, hyprstub  `drift lint` (lint_docs: links in the Markdown, page sizes, part READMEs, popout file names; lint_ipc: one IPC shape; lint_network: the hosts in the code against NETWORK.md; lint_notice: every foreign file, picture and sound in NOTICE.md; lint_helpers: how helpers read settings, log and pass shellcheck; lint_programs: what the parts run against deps.json and `needs`; lint_surfaces: no surface bound or ruled by hand), `drift test` (hyprstub: Hyprland's socket for the headless suites)
│       ├── schema                         the JSON Schemas of schemas/, checked without a library
│       ├── doctor, hypr, ownhypr, tools   `drift doctor`: the module included, the user's own Hyprland files, colours, Bluetooth and fallback units
│       ├── memory, heal, keys, report     `drift mem`, `drift heal`, `drift keys` (and Drift's key list for `drift docs`), `drift logs`, `drift report`
│       ├── install, setup, greeter, uninstall, originals, reload, onoff, new  `drift install`, the hand steps after it `drift setup`, the login screen `drift greeter`, its way back `drift uninstall`, `drift reload`, `drift parts on|off`, `drift new`
│       ├── trying, wayland                `drift try`: the sandbox and what runs it; the desktop its window opens on, over its Wayland socket
│       ├── apply, theme, deps, update, show, release  `drift apply`, `drift theme`, `drift deps`, `drift update`, `drift show`, `drift release`
│       ├── settings, settings_cli, sync, location `drift settings` and the one writer of settings.json, `settings set|reset|list|diff|export|import`, `settings sync` (shared between machines); the location from the internet address
│       └── migrate                        `drift migrate`
├── templates/           what `drift new` generates parts from
├── examples/widgets/    small drop-in widgets to copy (`drift new drop-in … --from`, [WIDGETS.md](WIDGETS.md#start-from-an-example))
├── schemas/             JSON Schemas of part.json, a drop-in's widget.json and deps.json (lint checks the repo's, doctor the machine's drop-ins)
├── tests/               unit/ (node *.test.mjs and Python test_*.py, one runner: `drift test unit`), qml/ (headless Quickshell suites: qml/bar
│                        the bar without windows, qml/notify drift-notifications and the bar's list on a private D-Bus, …), selftest.py (sandboxed install),
│                        try/ (`drift try` from end to end), showcase/ (checks and the README's pictures in a nested Hyprland: [Nested sessions](TESTING.md#nested-sessions))
├── skills/drift/        the skill for coding agents that drive Drift (with AGENTS.md; `drift install` links it into ~/.claude/skills/ and the like where that folder exists)
├── hooks/               pre-commit: who it is by; pre-push: the gate, `drift test --changed` ([Hooks](TESTING.md#hooks))
├── docs/                STANDARDS, PROCESS, WIDGETS, MEMORY and this file
└── .github/workflows/   `main`: lint, unit tests, self-test; pull requests of others: `drift test` on a clean Arch and Ubuntu; the build recipes by hand
```

The repo lives in `~/Projects/drift`. **Nothing is copied:** `drift install` links each part to where Quickshell, systemd and Hyprland look for it, so an edit in the repo is the edit the desktop runs. Links inside the repo (a surface's `kit/` and `parts/`; `kit/qs/ui-defaults.js`) are relative, so they work through the install links and in any checkout. `drift lint` fails when a program in `bin/` or a module in `bin/drift_lib/` is missing from the tree above. A shader (`.frag`) says in its "After a change:" line how its `.qsb` is built; `drift lint` builds it again with `qsb` and fails when the tracked `.qsb` holds other shaders (a WARN without `qsb`).

## Processes

**One Quickshell process per surface**, each its own systemd user unit (`drift-<surface>.service`, the "Runs as" column below): the bar, notifications, launcher, dock, OSD, overview, switcher, clipboard, power menu and password dialog; the settings app on demand. A crash or restart stays in its own process, and `drift update` restarts only the surfaces whose files changed. Pages and widgets run inside a surface (their host); tools run as their own small programs (`drift-wallpaper`, `drift-night-light`, udiskie) or as nothing but files Hyprland reads. Surfaces talk through Hyprland global shortcuts and, for the notification list, one socket ([Signals between parts](PARTS.md#signals-between-parts)).

The split was kept when what each process holds was lowered ([MEMORY.md](MEMORY.md)). One long-running shell process for every always-on part was considered and dropped.

### Surface files

A surface that opens and closes (clipboard, power, polkit, launcher, OSD, overview, switcher, desktop) names its files by role:

| File | Role |
|---|---|
| `shell.qml` | the process: `SurfaceShell`, its IPC and keys; the surface's id is `surface` |
| `<Name>.qml` | the windows: the state (in a `Scope`, or as its root where callers use its whole API: launcher, overview, switcher) and one window per monitor |
| `<Name>State.qml` | the `SurfaceState` (open, close, the monitor) and what the surface knows, without a window; tests load it alone. Not `State.qml`: QtQuick's `State` would win |
| `Card.qml` | what one window shows, given the state |
| `Config.qml` | the settings it derives (`Config.conf.<key>` for the rest) |

Other files are parts of a window or the card (`LauncherWindow.qml`, `EntryRow.qml`). `drift new surface` writes these files. A bar popout's root id is `popout`. `drift lint` checks the ids.

### IPC

Every surface answers `qs -c <surface> ipc call <surface> <verb>` through `SurfaceIpc` (kit/qs): `toggle`, `open`, `close` on the monitor under the pointer where it opens, `state` (everywhere) a small JSON for tests and `drift doctor`; its own verbs keep their names. `drift lint` checks this table against the code. `polkit cancel` and `osd popup` are old names, kept for one release. Test hooks answer on the target `test`.

| Target | Verbs |
|---|---|
| `bar` | `close`, `state`, `popout`, `notifications`, `deafen`, `mute`, `unmute` |
| `clipboard` | `toggle`, `open`, `close`, `state`, `openOnMonitor` |
| `desktop` | `toggle`, `open`, `close`, `state` |
| `dock` | `state`, `hold`, `release` |
| `greeter` | `state` |
| `launcher` | `toggle`, `open`, `close`, `state` |
| `notifications` | `state`, `toggleDnd`, `setDnd`, `clearAll`, `unread` |
| `osd` | `toggle`, `open`, `close`, `state`, `popup`, `preview` |
| `overview` | `toggle`, `open`, `close`, `state` |
| `polkit` | `close`, `state`, `registered`, `cancel` |
| `power` | `toggle`, `open`, `close`, `state`, `openOnMonitor` |
| `settings` | `open`, `close`, `state`, `find` |
| `switcher` | `toggle`, `open`, `close`, `state`, `next`, `prev`, `commit`, `release` |

## Helper programs

The programs in `bin/` and a part's `helpers` work one way (`drift lint` checks the first three):

- **Settings:** through `drift_lib.settings` (`conf(store id)`, `typed`, `load_store`) in Python, `drift settings get` in shell; never a `json.load` of settings.json of their own.
- **Logging:** one line form, `<name>: <text>` on stderr, which the unit's journal keeps: `log = partial(drift_lib.helpers.log, "<name>")` in Python, `drift_log <name> <text> [priority]` from `bin/drift_lib/log.sh` in shell (outside a unit it also writes the journal, tagged `<name>`).
- **Shell:** shellcheck-clean (deps.json, test group); a finding left as it is carries `# shellcheck disable=SC<n> # <why>`.
- **Watching a file:** inotify through ctypes in Python (drift-night-light's `Watch`: no package, no polling). drift-wallpaper does the same. `inotifywait` (the webcam watch, `kit/services/Privacy.qml`) and polling are older ways, left until those helpers change.

## Where to build what

| You want… | Build it as | Why |
|---|---|---|
| Something in the bar | a widget: `drift new widget <Name> "<what it shows>"`, its pill in `parts/<id>/Widget.qml` ([WIDGETS.md](WIDGETS.md#widgetqml): the contract built-ins and drop-ins share) | The bar loads every widget through one slot (`surfaces/bar/bar/Slot.qml`); nothing in the bar changes for a new one. A widget only one machine needs is a drop-in instead ([WIDGETS.md](WIDGETS.md)). |
| Its own window, panel or overlay | a surface: `drift new surface <name> "<what it is>"` | Own Quickshell config + service: restarts on its own, can't take the bar down, hot-reloads while developing ([Known quirks](GOTCHAS.md#known-quirks)). |
| Its own settings page for something that runs inside another part's surface (Landing in the launcher) | a page: a part folder with `"kind": "page"` and `"host": "<surface part id>"` in its part.json; the host imports `parts/<id>/defaults.js` and reads `<id>Conf.<key>` | A separate name and page without a second service; lint checks the keys against the host's files. |
| Something several parts use | the kit | Written once; parts import it. |
| A program, a script or a JS file only one part (or one family of parts) needs | a file in that part's folder; a program is named in its part.json `helpers` and `drift install` links it into `~/.local/bin/` (the calendar's `drift-calendar` and `events.js`) | The part stays self-contained: removing its folder removes it completely, `drift lint` fails on a file outside `parts/` and `tests/` that names a widget ([WIDGETS.md](WIDGETS.md#self-contained)). |
| A program that runs with the session (a tool the bar needs; playerctld, xembedsniproxy) | a unit with `PartOf=drift-session.target` and `WantedBy=drift-session.target`, in the shape the others have (Slice, the Hyprland condition, `OnFailure=drift-failed@%n.service`, `Restart=on-failure`, a Quickshell unit's `Environment=` set), never `hl.exec_cmd` | Starts and stops with the Drift session, restarts, `drift doctor` sees it and a failure shows; lint checks the unit. A unit that differs says why in a `# differs: <Key>: <reason>` line (Environment: `# differs: Environment: <VAR>: <reason>`), and lint fails on one that does not. |
