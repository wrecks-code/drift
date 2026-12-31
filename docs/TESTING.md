# Tests and hooks

The git hooks, the push gate, the suites and how to try something in a nested session. Back to [DEVELOPING.md](DEVELOPING.md).

## Hooks

`drift install` sets `core.hooksPath` to `hooks`, so every worktree uses its own. Never `--no-verify`.

- **pre-commit** checks who the commit is by, **commit-msg** its message (the deny list, below). No tests.
- **pre-push** is the gate: `drift test --changed <sha>`, on a clean copy of the pushed commit, so a file never added fails it. Lint,
  and beside docs and tests alone the suites of `GATE` in `bin/drift_lib/testing.py`: the unit tests without the long files
  (`unitquick`), every surface's real `shell.qml` on a headless sway (`shells`), every `Config.qml` (`probe`), every widget in the bar's
  host (`barhost`), and a surface's own suite when it is in `GATE_OWN`. `GATE_SECONDS`, 30, is the most it may take. A path in `CAREFUL`
  runs all unit tests and the self-test instead of the quick ones. It waits for no other run. A suite that fails runs once more alone:
  passing then is a WARN and a line in `~/.local/state/drift/flaky.log`.

**Words that must not leave the machine** (`drift deny`, `bin/drift_lib/deny.py`): a private list in
`~/.config/drift/deny-words`, never committed (mode 600, one entry per line, `#` starts a comment; a
word is found in any case, also inside a longer one, `/…/` is a regular expression). For an employer's
name, mail addresses, customer names, host names, serials, network names. Without the file nothing is
checked. With it:

- `drift lint` reads every file git knows, its name and its bytes (a picture's metadata too).
- pre-commit refuses an author or committer the list names, commit-msg a message, and pre-push author,
  message and added lines of every commit the remote does not have yet.
- `drift gh <args>` is `gh` with the title, body and files checked before anything is sent.
- `drift doctor` warns when the checkout would commit under a name on the list.

A refusal names the file and line and the number of the list's entry, never the word. pre-push also refuses a branch or
tag that shares no commit with the remote's `main`: it belongs to another repository.

## The full run

`drift test` runs everything on the working copy, `drift test <suite…>` only these (an unknown name lists them), `drift test --commit <rev>`
everything on a clean copy of a commit. The daily run is `drift test --fresh` on `origin/main`, at idle priority and with nothing on the
desktop; after green suites it runs the showcase checks ([below](#nested-sessions)). Its result: `drift test --last`,
`~/.local/state/drift/daily-test.log`.

- **Side by side:** `SUITES` is ordered longest first. A run takes a test slot (cores // 8 of them, `DRIFT_TEST_SLOTS`) and starts its
  share of the suites at once, the next one only while 4 GB of memory are free (`DRIFT_TEST_FREE_GB`). `DRIFT_TEST_SLOWER=2` doubles
  every time limit.
- **Unit tests:** each Python file is a process of its own, the long ones several (`UNIT_PIECES`): two tests must not share a fixed
  path, port or name.
- **Never twice:** a full run that passed keeps the tree it tested (`~/.local/state/drift/test-passed`); the same code is skipped
  (`--force` runs it).
- **`drift update`** on a machine with a daily-run record goes only as far as `main` passed there; `--test` runs the full run first,
  `--untested` goes on without. `drift show` waits for neither.
- **The real files:** the suites with windows take `Overlay.qml` and each surface's own window with only `PanelWindow` replaced
  (`overlay_stand_in`, `StandInPanel`); Hyprland is `tests/qml/fake_hypr.py`.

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

`.github/workflows/test.yml` runs `drift test --static` (lint, unit tests, self-test) on every pull request and push to `main`. The whole `drift test`, on Arch and on Ubuntu 26.04 (there with Quickshell built by the recipe in `deps.json`, cached), runs for somebody else's pull request, a release tag and by hand. A newer push ends the run before it.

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

Tidy demo content hides layout bugs that a machine in use shows at once. `tests/fixtures/real/` holds content in the shape real
machines have: long monitor names, window titles with 300 characters, RTL, CJK and emoji, apps without icons, none to 40
notifications ([README](../tests/fixtures/real/README.md)). A suite that draws content uses these.

`settingslayout`, `popoutlayout` and `surfacelayout` lay out every settings page, bar popout and surface
on them and check the same for all: no text cut, no text outside its box, no rows on top of each other, one height per group
(`tests/qml/surfacelayout/layout.js`). A page that needs an exception fixes its layout instead.

## Nested sessions

- **The suites' own compositor:** what needs a window gets a headless sway (`headless_sway` in `bin/drift_lib/testing.py`) with its own
  runtime dir, home and no session bus. It shows nothing and opens no device. Without sway those suites fail; they never use the session's display.
- **`drift try`** ([INSTALL.md](INSTALL.md#try-it-first-drift-try)) opens Drift in one window. `drift test try` works it from end to end.
- **`tests/showcase/make.sh`** starts a nested Hyprland with three outputs inside a headless sway, with a demo home, stubs and buses of its
  own, and runs Drift's surfaces from the checkout in it. `--keep` keeps its folder in `/tmp/ds.*`.
- A nested Hyprland of your own is a window on the live desktop: one at a time, its own runtime dir (short path), config, home and D-Bus
  session, its pid remembered and its process group ended after the check. Never start another desktop shell or compositor on a desktop in
  use, and never Hyprland with `LIBSEAT_BACKEND=noop`: it opens the real keyboard and mouse.

**The README's pictures** come from that session too, except the film on top (`hero.webp`), which is recorded
separately with a browser and an editor: `tests/showcase/make.sh --pictures [name …]` records them into `docs/media/showcase/` (`pictures.sh` has a function for each, `pictures.json` the settings,
`animate.py` makes the animated WebP; `wallpaper.txt` names the photo's source). It says which programs,
icons and cursors it misses (Nemo, `eza`, `bat`, ImageMagick, Papirus, …). Look at every frame before a commit:
the pictures are public.

**Checks in that session**: `tests/showcase/make.sh --check [name …]` runs what only a real Hyprland shows
(`tests/showcase/checks.sh`): stacking over a fullscreen window, clicks across monitors, and that no surface logs a line of
`RUNTIME_ERRORS` (`bin/drift_lib/paths.py`). The daily run includes it.
