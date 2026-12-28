# Tests and hooks

The git hooks, the push gate, the suites and how to try something in a nested session. Back to [DEVELOPING.md](DEVELOPING.md).

## Hooks

`drift install` sets `core.hooksPath` to `hooks`, a path relative to the checkout, so every worktree
uses its own `hooks/` and a new hook is on wherever the commit that adds it is checked out (after
`drift update`). Never `--no-verify`.

Both test what is committed, never the working copy: a temporary worktree of the commit (for
pre-commit, a commit of the index nothing points to) in a temp folder, where that commit's own
`bin/drift test` runs; the copy is removed afterwards. A file never added or a change left unstaged is
not in it, so it can't make a commit pass (or fail). `drift test --commit <rev>` is the same by hand,
and the entry point for a run on a fresh checkout. Setting up the copy takes under a second.

- **pre-commit**: `drift test --staged`, lint plus the suites the staged files can break, in
  seconds for a doc or a single part. The table is `PREFIXES` (with the rules for `parts/<id>/` and
  `surfaces/<id>/`) in `bin/drift_lib/testing.py`: docs and the README run lint only; a part's
  `Settings.qml` runs `unit` and the settings app's suites (`PAGES`), its other QML `unit`, the bar's suites and `barhost` (and the settings
  app's when a page names the type), its other files (part.json, defaults, programs) all of these with `selftest` and `probe`, each
  with its own suite; a surface's QML runs `unit shells`, its other files `selftest` and `probe` too, each with
  its own and its part's `suites`; `kit/`, `bin/drift_lib/testing.py` and any file no rule maps run everything. A part also
  runs the suites whose tests import it (`import "parts/<id>"` under `tests/qml/`), and those named
  under `suites` in its part.json (`tests/unit/test_suites.py` holds that list to the imports); a
  part file a core `links` entry puts into `kit/` runs what the kit runs. It prints
  which suites it picked. A new folder or test suite gets its line there (`tests/unit/test_suites.py`
  checks every name in it is a suite). A surface's own test is `tests/qml/<qs>/shell.qml` (the one
  `drift new surface` writes): with no suite of that name in `SUITES`, `drift test <qs>` runs it next
  to the surface's files on a headless sway of its own, and every change to the surface or its part runs it.
- **pre-push**: `drift test --changed <sha>` for the tip of each ref being pushed (a deleted ref:
  nothing), once, not per commit: lint plus the suites of the files that commit changes since it
  left `origin/main` (their merge base, so a branch that merged `main` counts only its own files;
  `origin/main` as fetched last, and none: everything), by the same table as pre-commit. With
  `DRIFT_FULL_GATE=1` on the push it runs `drift test --commit <sha>`, the full run, instead: for a
  risky change ([PROCESS.md → Two lanes](PROCESS.md#two-lanes) says when). The full run on what was
  merged is `drift test --fresh`, before `drift update`. A suite that fails there runs once more,
  alone with lint, in the same copy: passing then is `WARN flaky: …` and a line in
  `~/.local/state/drift/flaky.log`, not a refused push. The commit gate (`--staged`), the
  daily run and a plain full `drift test` have the same second chance: several branches committing
  at once load the machine enough to fail a different timing check each time. And the push gate skips a commit whose tree the commit gate
  already passed with every suite the push would run (`~/.local/state/drift/staged-passed`):
  a one-commit branch ran the same suites on the same code twice. A branch of several commits still
  runs the push's suites, since its last commit gate ran only that commit's files.

**Words that must not leave the machine** (`drift deny`, `bin/drift_lib/deny.py`): a private list in
`~/.config/drift/deny-words`, never committed (mode 600, one entry per line, `#` starts a comment; a
word is found in any case, also inside a longer one, `/…/` is a regular expression). For an employer's
name, mail addresses, customer names, host names, serials, network names. Without the file nothing is
checked. With it:

- `drift lint` reads every file git knows, its name and its bytes (a picture's metadata too).
- pre-commit refuses an author or committer the list names, commit-msg a message, and pre-push author,
  message and added lines of every commit the remote does not have yet.
- `drift gh <args>` is `gh` with the title, body and files checked before anything is sent. Issues,
  comments and pull requests go out through it.
- `drift doctor` warns when the checkout would commit under a name on the list.

A refusal names the file and line and the number of the list's entry, never the word. pre-push has one check that needs no list: a branch or
tag that shares no commit with the remote's `main` belongs to another repository and is refused.

**One run at a time:** every run of lint and suites (a plain `drift test`, the one in a clean
copy that the hooks, `--commit` and `--fresh` start) first takes a machine-wide test slot, `flock` on
`~/.cache/drift-test-slot.<i>`; there are cores // 8 of them (at least 1, `DRIFT_TEST_SLOTS` sets
another number), and one run starts its suites in a pool of cores // slots threads, so the
slots together do not overcommit the machine. A run that finds them all taken prints "waiting for a test slot (N busy)" once and
waits, without a timeout: parallel sessions and gates queue instead of slowing each other into timing
failures. A run inside one that holds a slot takes none (`DRIFT_TEST_SLOT_HELD`).
On a slow machine `DRIFT_TEST_SLOWER=2` doubles every suite's time limit.

**Memory has a limit too:** a run starts its next suite only while 4 GB are free (a quarter of the memory on a
machine with less than 16 GB; `DRIFT_TEST_FREE_GB` sets another number), else once one of its suites has ended.
One suite always runs, so a full machine makes a run slow, never stuck.

Neither runs the same code twice: a full run that passes stores the tree it tested in
`~/.local/state/drift/test-passed` (the last 50, one a line; by hand that is the working copy's,
tracked and new files, through a throwaway index), and a full run, `--staged`, `--changed` or
`--commit` on a tree in it prints that it passed before and stops. A working copy with a new file has another tree than the
commit without it, so the push still runs. `drift doctor` reads the same file: "this code passed
`drift test` on this machine", or a note when it has not run here yet (a commit pulled by `drift
update` passed the pusher's hook; the daily run tests `main`'s merge), a warning only for changes
nobody committed; it runs no suite itself, and warns when `core.hooksPath` is unset or points elsewhere. Any changed file means a new tree and a new run. `drift test --force` runs anyway (a
new Quickshell or Qt changes the result, not the code). So while building: `drift lint` and the suites
the change touches (`drift test unit`, `drift test settingsapp` …), then commit and push: the push runs
the suites of what changed, the next commit or push of code a full run passed runs nothing. Every run
ends with the seconds each suite took, longest first. `SUITES` is in that order too: a long suite
started late sets the length of the run. `drift test unit` runs each Python test file in
its own process, side by side: a test file must not share a fixed path, port or name with another one.
The long files run in several pieces (`UNIT_PIECES`: `test_hypr.py` in 8, `test_update.py` in 6), each with
its share of the tests, so two tests of one file must not share one either. It always runs all of them: they
take about 20 s, and a table of which file belongs to which change would sooner or later leave one out.

Both [lanes](PROCESS.md#two-lanes) use them: the fast lane's push to `main` and the issue lane's push
of its branch both run the push gate on what is pushed; the full run on `main` comes before
`drift update` (below).

**`drift update` waits for it**: on a machine that keeps a daily-run record
(`daily-test.json`: the timer or `drift test --fresh` ran there), `drift update` does not move to
code whose tree has no passing full run in a clean copy on that machine (the stamp, or the daily
run's tree): it goes as far as the newest commit on `main`'s first-parent line that passed (`main`
moved on during `drift test --fresh`), and refuses when there is none. `--test` runs that full
run of the target commit first and updates to exactly that commit when it passes (Settings →
Updates: "Test and update"); `--untested` updates anyway. `--check` (and Settings → Updates) shows it
as a WARN line and `untested`, `tested`, `testFailed` in its JSON. An install that never tests `main`
updates as before.

**The daily run** tests the merge on `main` as merged, which no hook sees: `drift test --daily
on` switches on `drift-daily-test.timer` (off unless switched on; `drift install` only links it). Every
hour the timer starts `drift test --daily run`, which does nothing on battery (`ConditionACPower`),
while a fullscreen window has the focus, within 20 hours of its last run or when `origin/main`'s code
is the one it tested last; otherwise it fetches and runs `drift test --force` on a clean copy of
`origin/main` at idle CPU and I/O priority, offscreen with the session's display removed (the five
window compile checks get `drift test`'s own headless sway, as everywhere). The result: `~/.local/state/drift/
daily-test.json` and `daily-test.log`, the stamp on a pass, a notification on a failure and on the
first pass after one, a line in `drift doctor`. After green suites it runs the showcase checks
(below, "Checks in that session"). `drift test --fresh [--force]` runs it by
hand, `drift test --last` shows the last result.

A push to `main` from such a machine starts it at once, in the background (the pre-push hook: `drift test
--daily soon <sha>`), whatever the 20 hours say: it waits up to two minutes for the push to arrive and then tests
what `origin/main` is. Not on battery or behind a fullscreen window: then the note
(`~/.local/state/drift/main-pushed`) stays and the timer's next hour takes it up.

**The window tests use the real Overlay**: the headless three-monitor suites (clipboard,
power, polkit) get `StandInOverlay.qml` made from `kit/qs/Overlay.qml` at the start
(`overlay_stand_in` in `bin/drift_lib/testing.py`): only `PanelWindow` becomes a plain window of the
screen's size, the layer settings and the window's anchors go, and the window takes the keyboard
on the panel's monitor as Hyprland does for an Exclusive layer. Where it maps, the click outside,
Appear with its `finish()`, KeepAlive and the scrim are the real file's; a change there is tested,
not a copy of it. The run fails loudly when the real file no longer has what is replaced.
Surfaces with windows of their own (switcher, launcher, overview, dock) get theirs as
`StandInPanel` the same way. A stand-in for a kit service (`tests/qml/wifi/Network.qml`) may have
no name the real one lacks: `drift test wifiprompt` fails on one (`stand_in_strays`), and
`drift test dockmenu` on a name of its dock (`tests/qml/dockmenu/Host.qml`) that `Dock.qml` lacks;
their own helpers are listed on their `// Stand-in only:` line.

**The overview and the dock** have suites of their own on the three monitors against
`fake_hypr.py`: `drift test overview` (open, keys, the pointer's pick, one picked card, Enter,
Escape, a click outside, the toggle), `drift test dock` (each monitor's apps, smart / always /
never, a window that opens or closes, a pinned app; Hyprland events through its events file).

## The install proof

`tests/install/run.py` installs Drift in a fresh `archlinux` and a fresh `ubuntu:26.04` container, both at once, and ends with 0 only when `drift doctor` has no FAIL there. It needs Docker 28 or newer and is no part of `drift test` or the hooks: run it by hand after a change to the install, setup, uninstall, `deps.json` or the README's install block, not for every merge. With `--full` it comes before a release: `drift release` refuses until such a run passed on both for the files an install goes through (`PROOF_PATHS` in `bin/drift_lib/release.py`; noted in `~/.local/state/drift/install-proof.json`).

```sh
tests/install/run.py                    # both; also: arch, ubuntu
tests/install/run.py --tree <folder or git url>
tests/install/run.py --full             # Ubuntu's builds from source too, and the whole drift test on both
tests/install/run.py --fresh            # today's images and packages, every program built, instead of the kept ones
```

- It runs the commands of the README's own install block, line by line, as a user with sudo under the container's own systemd (no `--privileged`), from a clone with one commit and no release tags. By default that is the committed HEAD, never the working copy.
- The clone comes from a local copy, not from the README's address; `--tree https://github.com/wrecks-code/drift.git` tests that one.
- The packages are downloaded into an image layer once and installed anew in every run.
- What Ubuntu's long builds installed is kept in `~/.cache/drift-install-proof/built/` and put back in the next `--full` run, until the recipe in `deps.json` or the version of a package it is built with changes (Mission Center, which has no pinned version: for the calendar week). The run says which are kept and from when. So a run that failed late repeats what failed, not the builds before it.
- Then it builds what `drift deps` names, runs `drift doctor`, loads every surface on a headless sway, lets Hyprland check the config, commits and pushes through the hooks (a new machine has no deny list), uninstalls and compares the home with the one before, and repeats the setup in a home with a `hyprland.conf` or `hyprland.lua` of its own.
- Without `--full`, Ubuntu leaves out the long builds (Hyprland, hypridle, Quickshell, awww, Mission Center) and starts no surface; the summary says so.
- What doctor says only because it is in a container is printed under "set aside" with the reason, from a short list in the script; any other FAIL fails the run. A container shows no Hyprland session, no login screen and no GPU.
- It takes at most half the cores and no more than six, at low priority. The logs are in `~/.cache/drift-install-proof/`.

## GitHub's checks

`.github/workflows/test.yml` runs on every pull request, on every push to `main` and by hand: `drift test --static` on Ubuntu, the whole `drift test` on Arch and on Ubuntu 26.04 (there with Quickshell built by the recipe in `deps.json`, cached). A new push to a pull request ends the run before it. They are the checks of a contribution from someone whose machine has no hooks set up; the gates above stay as they are.

A pull request's code runs there, so the jobs get no secrets, a token that only reads, and actions pinned to a commit (the version stands behind it; a newer one means a new hash). Every job runs only in a public repository, where the runners are free; a private copy skips them all. `recipes.yml` builds every recipe of `deps.json` once and is started by hand, after a pin changed.

A container is not a desktop: it has no systemd user session and no graphics card, so the test that an app gets a scope of its own is skipped there, as are the one that needs a real Hyprland and the `try` suite, which needs a graphics card (`drift test` names each as a WARN). The jobs run `drift test` as a user of their own (it refuses root), one suite at a time and with doubled time limits (`DRIFT_TEST_SLOTS`, `DRIFT_TEST_SLOWER`), because the runners have few cores. A test must not count on the machine it runs on (its keyboard layout, its drives, its installed icons): it brings a stand-in.

What a job does, by hand: `docker run --rm -it --init --cpuset-cpus 0-3 -e PYTHON_CPU_COUNT=4 -v "$PWD":/src:ro archlinux:latest`, then the job's commands on a clone of `/src` (`PYTHON_CPU_COUNT`: `drift test` counts the machine's cores, not the container's). To check a changed workflow file: `actionlint .github/workflows/*.yml`.

## Writing a headless test: wait for what you check

About twenty "fails under load" issues had one cause: a test waited a fixed time,
then checked something a process, a file or a timer brings. Under load that comes later. A test
under `tests/qml/` uses `tests/qml/TestRun.qml` (the runner copies it next to the test, as
`Shot.qml`):

```qml
TestRun { id: run }
Component.onCompleted: run.steps([
    () => page.open(),                                   // at once
    [() => page.rows.length > 0, () => run.check("rows", page.rows.length === 3)],  // once it holds
    [1500, () => run.check("no second scan", scans === 1)]                          // only for "did not happen"
])
```

`check(name, ok, info)`, `done()` (the result line and the exit code), `waitFor(cond, then, ms)`
(looks every 50 ms; after `ms`, 20 s by default, `then` runs anyway, not the suite's timeout; in
`steps` that is a failed check of its own, "step 3 of 8: what it waits for comes", because a condition
that never holds costs the whole wait in every run and nobody sees it) and `steps([...])`. A plain number of milliseconds is only for checking that
something did not happen in that time. `drift lint` fails on a `Timer` in `tests/qml/` that waits
200 ms to 10 s and calls `check` (a longer one is the run's deadline); a file not moved yet carries
`// wait-exempt: <why>`.
It fails too on a `[ms, fn]` step of 200 ms or more whose `fn` calls `check`, and on a step runner
of the test's own (a Timer `stepTimer` or `poll`), in `tests/qml/` and `surfaces/*/tests/`: such a step
says why nothing should happen with `// step-exempt: <why>` above it. When the rule came, 29 suites
had 221 of them (`STEP_WAITS_KNOWN` in `bin/drift_lib/lint.py`); all are on TestRun's steps now
and the list is empty. A step that waits for a state that changes in the same pass of the event
loop as the key or click it sends next (a `Held`, kit/qs/Held.qml) goes one pass later, `[1, fn]`,
as a real key does.
## Real-shaped content

Tidy demo content ("Panel A", "DEMO-LEFT", every value at its default) hides layout bugs that a
machine in use shows at once. `tests/fixtures/real/` holds content in the
shape real machines have: monitors with long descriptions and serials, two of one model, a stored
monitor that is not connected; window titles with 300 characters, RTL, CJK and emoji; apps without
icons; notifications from none to 40 ([README](../tests/fixtures/real/README.md)). A new suite that
draws content uses these, not a tidy copy of its own.

`drift test settingslayout` lays out every page of drift · Settings on them, with a settings.json
where every part has a stored value that is not its default (switches the other way, numbers one up:
`real_settings()` in `bin/drift_lib/testing.py`), at 720 (the window's minimum), 800, 1100 and 1500 px,
`settingslayout2x` the same at `QT_SCALE_FACTOR=2`. One generic check for every page, no page of its own:

- a row's label is at least 100 px wide, and no word of a text is cut across two lines;
- a row and every text stay inside their card, a text inside its own box (segment, pill, tile) and
  2 px off a small box's edge; a text wider than its box elides or wraps;
- the boxes of one group share one height, and a segment or pill keeps its text on one line;
- no row's title shows a monitor's serial number; rows of one column don't overlap;
- no segments row has more than four options, every control ends on its row's right edge, and a page
  has three related links at most.

`drift test settingswindow` opens the real settings window floating on a headless sway: large, inside
the work area of three monitor sizes, and with the size it was dragged to after closing and opening.

`drift test popoutlayout` (`popoutlayout2x` at `QT_SCALE_FACTOR` 2; the surfaces: `surfacelayout`,
`surfacelayout2x`) does the same for every bar popout: each in a `PopoutCard` as the
bar shows it, at bar Size Small, Normal and Large, on the fixture
monitors (0, 1 and 3 of them), the meetings and all-day events titled like the fixture's windows, the
power profiles from the powerprofiles suite's fake (three profiles, a battery). Its checks live in
`tests/qml/surfacelayout/layout.js`, for any item tree: a text inside its box and off its edge, no
word cut, one height per group of pills, no rows on top of each other, and a segment's label with
the same room before and after it (within 1 px; across a choice of two to four). Last comes
the list behind the bell, and a check that it holds its notifications: `waitFor` goes on after 30 s
without its condition, so a list that never loaded once passed as an empty card. The
notification popups (`tests/qml/notify/popups.qml`) take the same checks with the fixture's
notifications; the switcher's windows carry the fixture's titles, the launcher lists its apps.
The widgets with a popout come from the registry (`popout_widgets`: a `popout: Component { }` in
`Widget.qml`, lint's own test); one that does not load fails the run, and Quick Settings' pages
(output, input, power, Wi-Fi, Bluetooth) are laid out after its tiles. The surfaces each have
a run of their own at both scales, one list in `SURFACE_LAYOUTS` that also makes an edit of the
surface run the suite: the launcher, switcher, clipboard picker and OSD at Small, Normal and Large,
the power menu, the dock (48, 128, 160 px icons, twelve apps, a two-digit count), the overview (cards
at 15, 30, 45 %) and the Wi-Fi and Bluetooth prompt cards in every kind of ask.

Texts under a clipping parent (tile previews, scroll areas) are left to that parent. It fails on the
commits from before these checks. A page that needs an exception fixes its layout instead.

## Nested sessions

**`drift test`'s own compositor**: the five suites that check a layer-shell window compiles
(bar, clipboard, OSD, password dialog, power menu) each get a headless sway (`headless_sway` in
`bin/drift_lib/testing.py`, through `temp_home(compositor=True)`): `WLR_BACKENDS=headless`,
`WLR_LIBINPUT_NO_DEVICES=1`, the pixman renderer, `xwayland disable`, its own runtime dir, home and
config, no session bus, its own process group (SIGTERM at the end, SIGKILL after 3 s, `setpriv
--pdeathsig` if the run dies), `ulimit -c 0`. It shows nothing and opens no device (no `/dev/input`
or `/dev/dri` among its fds, its sockets only in its runtime dir, no new client in `hyprctl clients`). It starts in about 10 ms and stops in 0.2 s.
Without sway (`drift deps`: drift · Updates needs it) those suites fail; they never fall back to the
session's display. Every other suite runs offscreen. Installing sway adds a "Sway" entry to the login
screen's session list; nothing else starts it.

That sway is the one other compositor `drift test` may start on the desktop's side, and only that way
(the Hyprland of `drift try` runs inside it). For a try in a
compositor of its own beyond that, there is a nested Hyprland with the Wayland backend,
and that is a window on the live desktop (class `aquamarine`). So:

- One nested Hyprland at a time, closed as soon as the check is done; never move or focus its window.
- Its own runtime dir with a short path (`/tmp/<x>`: a Wayland socket path has a limit),
  its own config and home, a private D-Bus session without service dirs (`testing.PRIVATE_BUS`).
- Remember its pid and end it in a trap (`setsid`, then kill the process group); never wrap it in
  coreutils `timeout`. Check that none is left afterwards.

**`drift try`** ([INSTALL.md](INSTALL.md#try-it-first-drift-try)) opens Drift in one window, the
quickest look at a change on a desktop that is not Drift's own. `drift test try` runs it on a headless
sway that draws on the graphics card (`renderer="gles2"`: a nested Hyprland hands its buffers over),
so nothing shows. It works the window with a mouse and a keyboard of its own (`tests/try/hand.py`),
looks around from inside the sandbox (`tests/try/inside.py`), then ends it in three ways: window
closed, killed, Ctrl+C. The home it is given and the running user services must be as before. Without
a graphics card, bubblewrap or Hyprland it is a WARN; `DRIFT_SHOT=<folder>` keeps pictures.

**The nested session** of `tests/showcase/make.sh` runs the
checks below. It builds a demo home in `/tmp/ds.*` (demo `settings.json`, wallpaper, app entries, a
seeded weather cache, stubs for `systemctl`, `nmcli`, `brightnessctl` and the like), takes
`~/.cache/drift-nested.lock`, starts Hyprland with three headless outputs in a headless sway of its own
(so nothing appears on the desktop and none has to run; `sway6.c` lets that sway offer the xdg-shell
version Hyprland asks for, and `click glide` holds a pointer so that no surface misses its first click), links
the surfaces into the demo home as `drift install` does (`binds.lua` binds only for one that is there,
the click that closes a panel on another monitor too), a private session and
system bus (the fake power and BlueZ services from `tests/qml/`) and a PipeWire of its own, runs the
surfaces from the checkout and drives them over IPC (`qs -p surfaces/bar/shell.qml ipc call bar popout
<widget id>` opens a popout like a click). `--keep` keeps the work dir. A failed
run keeps only its logs in `/tmp/ds.*`, and each run first removes the folders a day old that no
process uses (`/tmp` is RAM on a tmpfs, about 23 MB each); `drift doctor` warns
about more than five. Nothing of the live desktop's home, accounts or bus is reached.

**The README's pictures** come from that session too: `tests/showcase/make.sh --pictures [name …]` records
them into `docs/media/showcase/` (`pictures.sh` has a function for each, `pictures.json` the settings,
`animate.py` makes the animated WebP; `wallpaper.txt` names the photo's source). It says which programs,
icons and cursors it misses (Nemo, `eza`, ImageMagick, Papirus, …). Look at every frame before a commit:
the pictures are public.

**Checks in that session**: `tests/showcase/make.sh --check [name …]` runs the checks of
`tests/showcase/checks.sh` there, for what only a real Hyprland shows:
layer stacking over a fullscreen window (`hyprctl layers`, a pixel through `grim`), clicks across
monitors (`click.c`, a virtual pointer built at the start; needs `cc`, `wayland-scanner`,
`pkg-config`). Each prints `check <name>: ok` or `FAIL <why>`; the run exits 1 on a failure. Not part
of a plain `drift test` or the push gate: run it after a change to what it checks. The daily run and
`drift test --fresh` run it after green suites: a red check
is a red run (no stamp, so `drift update` waits; a notification), missing programs are
"skipped: missing …". `drift test --last` lists each check; the log is
`~/.local/state/drift/daily-showcase.log`. `drift update --test` does not run them.
The last check, `runtime_errors` (added to any list of names), reads every surface's log
(`qs-<surface>.log`, and `.earlier` for a restarted one): no line may match `RUNTIME_ERRORS`
(`bin/drift_lib/paths.py`, which `drift doctor` reads the journals with, a binding loop included).
What the demo home lacks on purpose is listed in `RUNTIME_KNOWN` in `checks.sh` with its reason.
The headless suites read the same pattern (`headless_result`); the binding loops known when it came
in are a ratchet (`KNOWN_LOOPS` in `bin/drift_lib/testing.py`), each until its issue is fixed: never
add to it. The popups' real windows load in the notifications suite (`tests/qml/notify/popups.qml`).
Every other runner puts its test in place of a surface's `shell.qml`; the `shells` suite loads
the real ones, all twelve at once on one headless sway with a private bus as session and system bus
(the notification server, the agents and the tray register there); the bar's shell loads the Wi-Fi and
Bluetooth prompts and the Bluetooth switch. Each must log
"Configuration Loaded" and no line of `HEADLESS_ERRORS`. The pattern also holds
`Cannot open`, `not attached to a window`, an anchor loop and `Cannot assign to non-existent
property`, and the bar host reads it like every other headless suite.

What does not work here, and why:

- **Hyprland 0.56.2 with no parent display**: it has only the DRM and Wayland backends (headless
  outputs are a fallback on top). With logind it fails at once (`CBackend::create() failed`): the seat
  belongs to the live session. With `LIBSEAT_BACKEND=noop` it opens the real keyboard and mouse through
  libinput (the user is in group `input`) before it fails: never use `noop` with it.
- **Another desktop shell or compositor** (gnome-shell, mutter, kwin, weston, cage, labwc, or sway
  other than as above): never start one on a desktop in use. `gnome-shell --headless` comes up without
  a window but aborts on exit, and on Ubuntu the crash dialog (apport) then takes over the desktop: any
  packaged program that crashes raises it while apport is on.
