# Settings

Reference for `parts/settings/` and `surfaces/settings/`.

The settings app, one window with every Drift page (`drift-settings.service`, `qs -c settings`, `"onDemand": true`: no `[Install]`, `Restart=no`). `drift settings [page]` starts it and `QS_APP_ID=drift-settings` names its window; it is gone when the window closes. It is never optional and has no `defaults.js`: its own switches are in the other parts' pages.

## Settings

**Pages:** the sidebar is generated from the parts (`kit/qs/Parts`, `part.json`); `nav.js` holds the groups (what each is for: [STANDARDS → The side list](../../docs/STANDARDS-SETTINGS.md#the-side-list)), the order (`pageAfter`), the card titles every page uses, the words a page never shows and the search (`search.js` in this folder), which also reads the lines of pages, the option lists in their JS modules and `parts/keys/drift-keys.json`.

Search folds case, hyphens and colour/color, finds a page by its part.json `keywords` and a row by its `rowKeywords`, and lists up to three matching rows of a page under it; Up, Down, Home and End pick a result in the field, Enter opens it.

The search is `search.js` here and `SearchIndex.qml` reads what it looks through, for the app and for the launcher, which offers rows with the row as the second line.

`drift settings <page> <words>` (IPC `find`) opens a page at the row the words find, ringed.

Bar widgets sit under the Bar: its Layout (`parts/bar/BarLayoutEditor.qml`) opens each one's page. A page id that is gone opens the page its settings went to (`moved` in `nav.js`).

`PageSwitch.qml` is the switch at the top of an optional part's page and of a widget; `Switches.qml` runs `drift parts on|off <id>` for a part, and for a widget changes `driftBar`'s layout (on puts it back next to its default neighbours).

Two page loaders take turns, so the old page leaves while the new one comes in.

The app keeps a history of the pages opened (Alt+Left, Alt+Right; after a link a back arrow by the title names the page it came from, and the page comes back scrolled where it was), opens on the page it was closed on when `drift settings` names none (`~/.local/state/drift/settings/last-page`), and has "Reset this page" (while a key differs; one write, `DriftPage.keepOnReset` leaves keys out) and "About this page" (the part's README) under the title.

A page with three or more sections (its titled cards, `DriftPage.sections`) lists them indented under it in the side list while it is open: a click scrolls to one, the one in view is marked while scrolling, and Up and Down (in the empty search field, or with the focus on no control) walk the pages and the open page's sections (`nav.js` `walk`, `sectionAt`).

**Undo**: Ctrl+Z puts the last change made in this window back, across pages, Ctrl+Shift+Z makes it again. `DriftSettings` keeps the history (`undoStack`, `redoStack`, the last 50 changes; a slider drag is one, `beginEditing`/`endEditing`); `surfaces/settings/UndoLine.qml` names each change for 5 s ("Changed Gaps between windows on Windows") with an Undo or Redo button. Undo writes through the store like any change (lock, version kept, `drift apply`). Values in session.json (the wallpaper) are not in it.

**Changed**: the app's own page `ChangedPage.qml` (`changedEntry` in `nav.js`, last in System) lists every setting that differs from its part's `defaults.js` (`DS.changed` in kit/qs/settings.js, the same compare as a row's reset button), a card per page in the side list's order: the row's label (read from the page file, `search.js` `rowLabels`), the value now and the default, a reset (the key leaves settings.json) and a click to the page. Keys no part reads are not listed (`drift settings prune` removes those).

**Welcome**: `Welcome.qml` (`welcomeEntry` in `nav.js`) opens once, at the first login after a new install, and again with `drift settings welcome`. It shows the keys of the launcher, the settings and the list of keys as Hyprland has them bound (`drift keys --json`, `capsOf` in `parts/keys/keys.js`), a link to Wallpaper, and the location rows of [parts/region](../region/README.md), with nothing chosen. It is in no list and no search, and the app never opens on it by itself.

`drift install` leaves the mark `~/.local/state/drift/welcome` in a home that has neither a `settings.json` nor the `drift` link, so an update never does. `drift-session` opens the page while the mark is there and removes it once the window has started.

## Keys

**Keys** (`part.json` `keys`): Super+comma runs `drift settings`; Super+F1 runs `drift settings keys` (Settings → Keys).

Page Up and Down and Ctrl+Tab move between pages ([key table](../../docs/STANDARDS.md#behaviour)).

## Files and units

The part installs `parts/settings/drift-settings.desktop` as `~/.local/share/applications/drift-settings.desktop`.

**Opening a page:** `drift settings` writes the page to `$XDG_RUNTIME_DIR/drift/settings/open` before the start, and `shell.qml` reads and clears it. A page is a part's store id, `changed`, `welcome`, or `widget:<folder>` for a drop-in widget.

**What it writes:** `~/.config/drift/settings.json` atomically through `DriftSettings`, `session.json` in place (wallpaper, hidden tray icons), nothing else. `drift apply` follows settings.json, not the page that is open: `SettingsApply` (kit/qs), in the bar and in this app, runs `drift apply --reload --if-changed` once the store rests after any change (a page, a restore, a hand edit, the CLI); `drift settings restore` and `prune` run it themselves. What it said per settings group is in `~/.local/state/drift/apply/problems.json`, which each page's `DriftApply` shows at its top. How pages are built: [SETTINGS.md](../../docs/SETTINGS.md#settings).

## Programs

A running app gets `qs -c settings ipc call settings open <page>`, which also focuses the window (`class:^drift-settings$`); `close` and `reload` exist too.

## Tests

`tests/showcase/make.sh --check settings_start` times five starts from `qs` to the mapped window.

Checked in a nested Hyprland on 1920×1080, 1280×800 and 3000×1876 at scale 2: `tests/showcase/make.sh --check settings_below_bar`.

**Tests** (`part.json` `suites`): `settingsapp`: `tests/qml/settingsapp/shell.qml` loads every page with the kit's rows in a temp home and checks what a row writes, `settingswindow` opens, resizes, closes and reopens the real window on a headless sway, `barlayout` (`layout.qml`) drives Settings → Bar → Layout with real pointer and keys. `settingskeys` works three pages (`keyboard.qml`) and the welcome page (`welcome.qml`) with the keyboard; `tests/unit/test_welcome_mark.py` and `test_session.py` hold that it comes once. `tests/unit/settingsnav.test.mjs` covers `nav.js`.

## Decisions

The window is a `FloatingWindow`, 1500×1100, at least 720×480, and no larger than the work area of the monitor it opens on (`surfaces/settings/fit.js`: the screen less what the bar reserves and gaps_out on each side; Hyprland centres it there, so a taller window stuck out under the bar). It is shown once Hyprland's monitors are read. A size the user drags is kept per monitor size (`~/.local/state/drift/settings/window.json`, `{"2560x1440": {"width": …, "height": …}}`) once the drag rests, asked of Hyprland so that a tiled, maximised or fullscreen size is not.

It reads its files once the entries have settled and builds the index a few pages per turn of the event loop; the app starts it 400 ms after its start (or at once for a typed search or a find), so the window does not wait for it.
