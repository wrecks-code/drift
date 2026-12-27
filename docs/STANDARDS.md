# Drift standards

The quality bar every part meets. `drift lint` enforces what a machine can check; the rest is on whoever builds the part (human or Claude). A part is done when every box in [Definition of done](#definition-of-done) is ticked.

## The idea

Drift is one product, not a pile of plugins. Every part looks, moves and behaves like the others, reads its settings the same way, and can be added or removed without touching the rest. It is a daily driver, so it must be boring in the best sense: no flicker, no surprises, nothing that breaks on an update without `drift doctor` saying so.

Drift is the whole desktop in the "Hyprland (Drift)" session; there is no other shell and no host mode. Ready, maintained tools first; Drift builds only what nothing else can do.

## Definition of done

- [ ] Created with `drift new` (or a `parts/<id>/` folder with the same layout: part.json, defaults.js, Settings.qml, Widget.qml for a bar widget).
- [ ] Every setting has its default in the part's `defaults.js` and nowhere else; widget, page and surface read through `qs/settings.js`.
- [ ] Shared things come from drift · Appearance (motion, panel colour, opacity, rounding, shadow). The part's own page holds only what is specific to it.
- [ ] Nothing another part already has is written again: a second copy goes into the kit instead (see [Building blocks](#building-blocks)). `drift lint` fails on a kit helper written again and on 10+ identical lines in two parts (the `drift new` skeleton excepted).
- [ ] Everything that appears or disappears uses `Appear` / `DriftReveal`; small transitions use the micro token. No fixed durations (or a `// motion-exempt: <why>` that holds up).
- [ ] "Reduce motion" (drift · Appearance) turns it into a fade; the engine does it if you use it.
- [ ] State is readable without colour: shape, icon, text or position carries it, colour only reinforces.
- [ ] All visible text is English, named by what the user sees.
- [ ] A bar widget follows the contract in [WIDGETS.md](WIDGETS.md#the-contract): left click its popout, right click its settings page (the slot's, never its own), middle click only through `quickAction()`, refresh in the popout heading, something to fold only in a `BarDetail` with `"display": true`. `drift lint` checks it; an exception has a reason in part.json.
- [ ] Every setting it needs outside the repo (a function in the user's Hyprland config, a Solaar rule) has a row in [Host settings](SETTINGS.md#host-settings); a program or font it runs has an entry in `deps.json` (both distros) and its id in the part's part.json `needs` (`drift lint` matches what the part's files run against both; a line that names a program it does not run, a window rule's class, says `needs-exempt: <why>`). Its Hyprland keys and rules are in `hypr/drift/` (`binds.lua`, `rules.lua`), never in a user's config; a Hyprland value the user picks is a setting of drift · Windows or Keyboard & Mouse.
- [ ] What a reader needs about the part beyond its page (keys, files it writes, programs it runs, what was measured or decided) is in `parts/<id>/README.md`, not in `docs/` ([PARTS.md → Reference per part](PARTS.md#reference-per-part)); a new command or option is in `bin/drift`'s usage text (`drift docs` copies it into [CLI.md](CLI.md)); a part with a service, helpers or files has its README (`drift lint`).
- [ ] `drift test` passes, `drift doctor` is clean (no FAIL, no unexplained WARN).
- [ ] Seen working live, and motion judged from a 60 fps recording, not from "it animates".
- [ ] Every file is in git (`drift git add`), committed, pushed (the pre-push hook runs lint and the suites of what changed, the push gate; `DRIFT_FULL_GATE=1` for a risky change, [PROCESS.md → Two lanes](PROCESS.md#two-lanes)). The daily run on `main` is checked by the next session ([PROCESS.md → The daily run](PROCESS.md#the-daily-run)).

## Building blocks

What to use for what is in [KIT.md](KIT.md#building-blocks) (bar widgets: [KIT-BAR.md](KIT-BAR.md)): settings, sizes, colours, popouts, lists, icons, processes. Use the block it names; never build a second one.

## One way each

The rules of the product review. Each names the kit item that does it and what holds it.

1. **Geometry and state levels are tokens.** Insets (`Sizes.panelPad`, `popoutPad`), control heights (`Sizes.buttonS/M/L`, `rowS/M/L`, `controlS/M/L`), popout widths (`popoutNarrow/Normal/Wide`), the ring width (`Sizes.ringWidth`) and the hover, pressed, selected, quiet and disabled levels (`Colours.*Level`, `palette.js` `states`) come from the kit like colours and radii. `drift lint` fails on a literal size, pad or inset, on an `x`, `y`, width or height in a surface or popout (every number of the expression; also implicit sizes, `border.width`, `Layout.*`, own `*Height`/`*Width` properties and any own property read in a width, height, size or place, whatever its name; no allowance list, each one left says `size-exempt: <why>`), and on an `opacity:` or `Qt.alpha` level of its own, a product or an own `*Opacity` included.
2. **One look each for hover, focus and selection.** Hover and press are a state layer (`StateLayer`, `Colours.fill`), keyboard focus is the `FocusRing`, selection a filled layer (`Colours.selected`) or a ring of `Sizes.ringWidth`. Every part uses these items (lint fails on a state of its own); focus never looks like hover.
3. **What leaves is frozen, what changes by data animates, and "Reduce motion" changes no geometry.** A closing panel keeps the content it had ([Motion](#motion); review holds it). A list over data that changes is a `KeyedModel` (kit/qs) or a `ListModel`, and rows that come and go by data have an `Appear` or `DriftReveal` each: lint `rows by data` fails on a Repeater, ListView or GridView in a surface or part over anything else than a literal, a count, a constant of its file or a JS module's value (`model-exempt: <why>` for a list fixed while shown); in the kit and settings app only when rows animate. Something that opens inside a panel is a `Fold` (kit/motion; review holds it). With "Reduce motion" nothing changes size or place over time: geometry takes `M.moveMs` or `Appear`'s `room`; lint `no Appear's raw progress` fails on a size read from `p`, `motion rules` on an animation ignoring it, and the `calm` suite checks it.
4. **Every window that opens and closes builds on `SurfaceState` or `OverlayOwner`** (kit/qs): the guard for a window whose panel left but never finished, no window on the other monitors, `screenGone` when its monitor goes away. Lint `windows` fails on a window whose own file, or a file that loads it, uses neither in code; a comment or a file beside it does not count (`window-exempt: <why>` for one that never opens or closes, the dock, the settings app's window, or one that takes no input, the tooltip window). `KeepAlive` runs only while something moves (`running`, `kick()`; review holds it).
5. **One source each.** Defaults only in `defaults.js`: lint `defaults` fails on a default written again in code, after `||`, after `??` or as `conf.x > 0 ? conf.x : 20`. Paths only from `Paths`: lint `paths` and `environment` fail on a folder worked out by hand. Monitors and focus only from `HyprMonitors` and `ShowOn` ([Choosing monitors](SETTINGS.md#choosing-monitors)): lint `monitors` fails on `Hyprland.focusedMonitor?.name` alone or `Quickshell.screens[0]?.name` outside the kit and the tests (`monitor-exempt: <why>`). Watched files only through `LiveFile`: lint `live files` fails on a `FileView` that watches or polls. Another part's files only when part.json `uses` names it: lint `part uses` fails on one it does not, a path into its folders too.

Two more, not about design:

- **Tests use real-shaped content and the real kit files.** No stand-in copy of a kit file (`drift test` makes `StandInOverlay` from `kit/qs/Overlay.qml` and fails loudly when it can't), fixtures shaped like what users have, and no fixed wait before a check: `TestRun.waitFor` (tests/qml), and lint fails on a Timer of 200 ms or more whose handler checks and on a step that waits a fixed time before it checks: a number of any size, an expression, a condition on the clock alone, a step runner of a test's own.
- **Settings keys are named by one rule:** [Naming settings keys](STANDARDS-SETTINGS.md#naming-settings-keys); lint fails on a time key without its unit.

## Settings

A part's settings page and its keys (the side list, picking the control, naming keys): [STANDARDS-SETTINGS.md](STANDARDS-SETTINGS.md).

## Motion

- Entering may cascade; leaving is one timeline and quicker than entering.
- Bar widgets that leave on their own leave calmly (`DriftReveal` uses `leaveScale` 2.5): a 140 ms exit read as a cut.
- Never put a `Behavior` on a value derived from another animating value: it restarts every frame and lags.
- Content that disappears with its container is frozen while it animates out (no text changing mid-exit).
- `Appear` lands the end state if frames stall (watchdog), so nothing stays half-visible or holds the keyboard.
- Widgets that react to load or traffic need a dwell time and a hold (Network Traffic: 8 s to appear, 6 s hold) so short spikes don't make the bar jump: `kit/bar/dwell.js`.
- Exempt from the timing tokens on purpose, each line with its `motion-exempt`: the privacy "breathe" pulse (a status, not a transition), `KeepAlive`. Not from "Reduce motion": the pulse then holds still, the dock's bounce is left out (`tests/qml/calm`, the `calm` suite).
- A `Behavior` that moves or sizes something (x, y, width, height, rotation, scale, a zoom) is timed with `M.moveMs(cfg)`, not `M.microMs`: 0 with "Reduce motion", so it lands in the next frame instead of sliding; colour and opacity keep the micro token's fade. `drift lint` fails on such a Behavior with `M.microMs`.
- "Reduce motion" reaches every animation: one outside `Appear`/`DriftReveal` and the micro token asks `M.reduced(cfg)` and skips or shortens itself (lint holds each animation to it: one that asks neither in its block, nor in an animation, Behavior or Transition around it, nor where code starts it, fails, unless `// motion-exempt: <why>`). It also switches Hyprland's window and workspace animations off (`drift apply`, `parts/hypr/apply.py` `READS`).

## Look

- Shared panel: dark or theme colour (the fixed palette), opacity, rounding and shadow from drift · Appearance. No per-part panel colours or alpha: every popup background is `DriftSettings.panel` or `panelSolid`, so Settings → Appearance → "Panel opacity" (`panelOpacity`, default 100 %) moves them all.
- Fonts: the UI font (drift · Appearance → Font, Manrope) for text, the mono font ("Numbers and codes", JetBrains Mono) for numbers that must not jump (or `font.features: { "tnum": 1 }`): `Sizes.font`, `Sizes.mono`.
- Sizes are steps of the scales (`kit/qs/scale.js`): bar popouts take `radiusL`, panels that stand alone `radiusXL`, cards and rows in them `radiusM` or `radiusS`: a list row (`ListRow`: launcher, clipboard, power menu) and a card `radiusM`, a popout's or menu's row (`PopoutRow`, `MenuRow`) `radiusS`. A value between two steps is moved to one; none is added.
- Colours are roles, never literals: `Colours` in surfaces and popouts, `look.<key>` in bar widgets (keys in `kit/qs/look.js`, filled by the Drift bar), `Ui` on settings pages; all read `~/.config/drift/colors.json` (`DriftSettings.theme`) with the one fallback palette `kit/qs/palette.js` under it, held equal to `theming/colors.json`. States use the four state layers and nothing between them. `drift lint` fails on a colour literal (`"white"`, `"#rrggbb"`, `Qt.rgba(…)`) in `surfaces/`, `parts/` and `kit/`; one that must stay (an invisible keep-alive dot, a canvas cut that only takes alpha) says why with `// colour-exempt: <why>`.
- An exemption (`// motion-exempt: <why>`, `colour-exempt`, `size-exempt`, `scroll-exempt`, `state-exempt`, `model-exempt`, `window-exempt`, `monitor-exempt`; `needs-exempt` and `registry-exempt` in shell and Lua; one parser, `common.py`) sits on the line it excuses or alone on a comment line just before it; `<kind>-exempt-file: <why>` excuses a whole file. `drift lint` fails on one without a reason and on one whose line the rule would not flag. Every way to be excused is counted and `bin/drift_lib/exemptions.json` keeps the numbers: each `<kind>-exempt` (a `-file` mark as the lines of its file), `// popout-root:`, `// api:`, `// Stand-in only:`, part.json `exceptions` and `oneWay`, and the files lint's own lists let off (`OLD_WORDS_ALLOWED`, `TIME_FORMAT_ALLOWED`). One more fails lint, one fewer warns until the kept number is lowered; a new exemption raises its number by hand, in the same commit, with the reason.
- Status never by colour alone. Muted/active/alert differ in shape, fill, icon or text as well.
- Drawn icons (Canvas) stay crisp at bar size and match the Material Symbols weight; check them zoomed in a screenshot, not by eye.
- The bar centre stays symmetric: the time is the exact screen centre (odd number of centre widgets, symmetric time pill).

## Behaviour

- A key that opens a surface never spawns a process: it fires a Hyprland global shortcut (`hl.dsp.global("drift<part>:toggle-<monitor>")`) that the running part listens to. A key for a one-shot command (volume, media, screenshot, recording, lock, the settings window, the rescue key Ctrl+Alt+Delete) runs it with `drift.run()` (`hypr/drift/core.lua`).
- A surface opens on the monitor under the pointer and takes the keyboard only there. Clicking outside or Escape closes it.
- One key table for every surface with a list or grid, in one place (`kit/qs/listkeys.js`, its test `tests/unit/listkeys.test.mjs`) and held by a check in each one's suite:

  | Key | Does |
  |---|---|
  | Tab, Down | the next entry, round to the first |
  | Shift+Tab, Up | the entry before, round to the last |
  | Page Down / Page Up | one page on / back: six rows in a list, one column (overview) or row (switcher) in a grid, all of a short menu (power); stops at the ends |
  | Home / End | the first / last entry |
  | Left / Right | a column in a grid; in the launcher Right at the end of the query opens a row's second level (an app's own actions), Left goes back |
  | Ctrl+Tab / Ctrl+Shift+Tab | the second axis, never Tab: the clipboard's filter, the launcher's next / previous section, the settings app's next / previous page |
  | Enter | act on the entry |
  | Escape | leave the second level first, then close |
  | Shift+arrow, Delete | overview: move the picked window a card on; close it |

  In the settings app the entries are the controls: Tab moves the focus from one to the next, Up and Down belong to the focused control, Page Up/Down and Ctrl+Tab change the page, Alt+Left/Right the history. A search field keeps Left and Right for its cursor while they have nothing else to do; Home and End select entries.
- Nothing pops up over a fullscreen game unasked. The dock stays away in real fullscreen.
- Opening something from a surface: close the surface first and let it release the keyboard, then act (otherwise Hyprland hands focus back to the old window).
- Everything is per monitor: never assume one screen.
- Names: part folder `parts/<whatYouSee>` (camelCase), the internal name; settings id `drift` + the folder name (`drift<WhatYouSee>`); files `Widget.qml` / `Settings.qml` / `defaults.js`, display name `<What you see>` in part.json (`drift · <What you see>` where it stands alone), service `drift-<part>`, layer namespace = service name, global shortcut app id `drift<part>` in lower case (`driftosd`, `driftswitcher`; `drift new` writes it). No "(Bar)" or "(Settings)" suffixes.
- The display name may differ from the folder where a shorter folder name reads better; these are the ones that do (from `part.json`, `drift docs`):

<!-- names:begin (generated by `drift docs`) -->
| Folder | Store | Shown as |
|---|---|---|
| `desktop` | `driftDesktop` | Desktop Menu |
| `greeter` | – | Login Screen |
| `hypr` | `driftHypr` | Windows |
| `idle` | `driftIdle` | Screen & Sleep |
| `input` | `driftInput` | Keyboard & Mouse |
| `landing` | `driftLanding` | Empty Workspace |
| `osd` | `driftOsd` | On-Screen Display |
| `polkit` | – | Password Dialog |
| `power` | `driftPower` | Power Menu |
| `region` | `driftRegion` | Region & Location |
| `rules` | `driftRules` | Window Rules |
| `session` | – | Login session |
| `streaming` | `driftStreaming` | Game Streaming |
| `style` | `driftStyle` | Appearance |
| `switcher` | `driftSwitcher` | Window Switcher |
| `wifi` | `driftWifi` | Network |
<!-- names:end -->

## Words

One word for one thing, in every string the user reads (settings, tooltips, notifications) and in the docs:

- **popout**: what a bar widget opens under its pill. Its heading is the widget's name, the same word as in Settings → Bar (never a second name such as "Agenda" for Next Meeting). Not the bell's: "Notifications" (Super+N). Neither a popout nor a widget's settings page says how to click or scroll ([WIDGETS.md → The contract](WIDGETS.md#the-contract)). Its file is `Popout.qml`, the type its `popout: Component { }` puts up; a second one beside it is `<What>Popout.qml` (`SkyPopout.qml`), never `…Panel.qml` or a name of its own (`drift lint`).
- **popup**: a notification or the OSD, which appear by themselves. Not a bar popout.
- **panel**: the shared look (colour, opacity, rounding) a popout, a menu or a surface draws on, not a thing you open.
- **Quick Settings**: the widget and the popout it opens. There is no "control centre".
- **Drift's notifications**: app "Drift", the summary names the topic.
- **A span of time**: "1h31m" in a pill, else "1 h 30 min" (`kit/bar/duration.js`).
- **Network**: the settings page for Wi-Fi, the cable and VPNs (store id `driftWifi`). "Wi-Fi" names only the wireless part (its card, the Quick Settings tile).
- **In code**: the kit's names for a press, a row's text and slots, an icon and a size step are in [KIT.md](KIT.md#words). Spelling: Qt's in property names (`color`, `litColor`), British in type names and in text (`Colours`, `NotifCentre`, "colour"); nothing is renamed for it.

A popout takes the keyboard when it opens: Escape closes it, Tab reaches every button and row, Enter or Space presses the one with the focus, the arrow keys move through its lists. The focus shows as the kit's `FocusRing`, the hover as a fill: the two never look alike.

## Host settings

- Some parts only work with a setting outside this repo: a function in the user's Hyprland config (keys and rules are Drift's own, `hypr/drift/`), a Solaar rule, a system file. They stay where they belong (dotfiles, `/etc`).
- **The one list is [SETTINGS.md → Host settings](SETTINGS.md#host-settings)**; do not repeat it anywhere else. A row goes in with the commit that makes a part need it, says what breaks without it, and goes when the part goes.

## Verifying

- `drift test` before every commit (the hook runs it), `drift doctor` after anything live.
- A bar widget is tested in the Drift bar (`tests/qml/bar`: the real strip and slot, its `Widget.qml` loaded as the bar loads it) and headless in a bare host (`tests/qml/barhost/shell.qml`).
- Surfaces: `drift reload <part>` (their file watch misses kit changes); `drift doctor` reports a failed reload (the old copy keeps running) or one still running older code.
- Before any live check that shows windows or reloads the bar: make sure no game is in the foreground.
- Motion is judged from a 60 fps recording (`wf-recorder -r 60 -o <monitor>`, from deps.json), frame by frame for exits. Settings can be tried without clicking by writing `~/.config/drift/settings.json` (everything reads it live), restoring the exact bytes afterwards.
- Visual comparisons: crop and zoom both screenshots and measure before naming a difference.
- Offscreen pictures of the prompts, the Wi-Fi join rows and the clipboard: `DRIFT_SHOT=<folder> drift test --force polkit wifiprompt bluetooth clipboard` (`tests/qml/Shot.qml`; without the variable the suites take none).

## Repo

- The kit holds nothing nobody uses: `drift lint` fails on a property, function or signal of a kit file named nowhere but in its declaration; one kept for someone says so with `// api: <who>`.
- The repo (`~/Projects/drift`) is the source; `drift install` links parts into place. `drift git` runs git in it from anywhere. A file never added works locally but is missing everywhere else: doctor warns, and the hooks fail (they test a clean copy of what is committed).
- A part's folder takes everything with it, its reference too (`parts/<id>/README.md`). `docs/` holds what spans parts: the layout, the processes, the commands, the hooks, the gotchas.
- Commit messages: `<part>: <what changed>` (`dock: …`, `kit: …`, `drift: …`).
