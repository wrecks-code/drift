# Updates

Reference for `parts/updates/`, `drift update` (`bin/drift_lib/update.py`) and release tags.

## Settings

What a user comes for: "am I up to date, and if not, get it". The page in that order:

- **Drift**: one status ("Up to date" with "Check now", "Update available" with the update button, "Updating…"), what is new in it (six changes, the rest behind "Show more"), the steps while they run and a failed update's until the next one.
- **System updates**: how many wait, a row only for a source with something waiting or a failed count, and "Install updates" in a terminal.
- **Health**: one line each for the programs Drift needs, the health check, settings sync and the crash report; what needs the user (a missing program, a problem with its fix, a key changed on two machines) shows under its line.
- **About**: what this machine runs (computer, system, kernel, Hyprland, Quickshell, Qt, Drift and its commit) from `drift version --json` (`bin/drift_lib/report.py` `about`, the same list `drift report` starts with); "Copy" puts it on the clipboard as plain text (`wl-copy`).
- **Advanced**: what the checkout follows, the steps the next update will run or the last one ran, optional programs that are not installed, and the earlier versions of the settings with Restore. The list of every installed program is in `drift deps`.

"Keep the last crash report" (`crashReport`, off by default; `apply.py` writes it as `~/.config/drift/crash-report.conf`) makes `drift heal --failed` also write it to `~/.local/state/drift/last-crash.md`, for an agent started later; off, nothing is written.

**Settings sync:** its line shows `drift settings sync`'s last result (`~/.local/state/drift/sync/status.json`): not set up (with the command that does), when it last synced, a problem, and each key changed on both machines with "Use the other" and "Keep".

"Sync now" runs one; the bar runs it on its own 30 s after a change and once after it starts.

## Files and units

A failed step stops the update and says why; what is left is kept in `~/.local/state/drift/updates/pending.json` with the commit the update came from (`from`), and the next `drift update` finishes it, or `drift update --back` returns to `from`. After a finished update `--back` returns to the version before it too (`moved.json` beside it); one step, not a history. The next `drift update` gets the newer version again.

## Programs

**Updating a machine** is `drift update` (or Settings → System → Updates, which runs it): it fetches, refuses with the reason on local edits (every edited tracked file named; `--stash` puts them aside before the move and back after it, and a clash with the new version undoes the half-applied pop and keeps them in the stash, named; `drift doctor` warns about them before an update does), on a history that split from origin or on a checkout that is neither a branch nor a release tag, then fast-forwards the branch to the newest calendar release on its upstream (it stays on the branch, only not at its tip; or, pinned to a tag, checks out the newest tag) and runs the steps the change needs.

They come from the changed files, not from prose (`derive` in `bin/drift_lib/update.py`); `drift install` also runs, with nothing new too, when an installed part's link is missing or stale (a checkout moved by `git pull`):

| Changed | Step |
|---|---|
| `deps.json` | the package manager, as root, for the listed packages that are missing now (hand-built ones are left as "pending") |
| a `part.json`, `systemd/`, a file added or removed in `hypr/`, `config/` or `bin/` | `drift install` |
| `bin/drift_lib/migrate.py` | `drift migrate` |
| an `apply.py`, `config/`, the `defaults.js` of a part with an `apply.py` | `drift apply --reload` |
| `theming/` | `drift theme` |
| changed or new code a surface loads (its folder, its parts, a widget: the bar, `kit/`: every surface) | restart of that surface, only while running, only with nothing but `qs` and the part's `helpers` in its cgroup and no fullscreen window focused; otherwise "restart pending"; the on-demand settings window gets the new code when it next opens |
| a new part's `part.json` (added) with a `service`, not `onDemand` | `systemctl --user enable --now` of its unit, unless the part is switched off here (`drift parts off`), then one Hyprland reload so its binds (`drift.on`) are there |
| `session/` | "pending": install the session files again by hand |
| always, last | `drift doctor -q` |

On a machine that tests main new code must have passed the full `drift test` here: `drift update` goes as far as the newest commit on the first-parent line that passed (`tested_on_the_way`: `main` moved on after `drift test --fresh`) and refuses when none did; `--test` first runs the full test of the target commit in a clean copy (`testing.test_commit`, the run `drift test --fresh` does, with the same record and stamp) and its "test" step names the failing suites when it is red; `--untested` skips the wait.

The update fast-forwards to the commit `status` looked at (`commit`), never to the branch as it is by then, so `main` moving during the test changes nothing.

Settings → Updates runs `drift update --json --test` when the check says `untested` ("Test and update", "Not tested on this machine" or "Tests failed: …" as the state), and keeps a failed update's log, its failed row first in word and icon, until the next update.

Steps after the pull run the new version's `bin/drift`.

Every restart waits at most 30 s.

After the restart step the update checks the units it restarted for 3 s ("Check the restarted parts run"): still active, the same main PID (no crash and restart in between), and a surface answers `qs -c <surface> ipc show`.

`drift update --check` shows what is new between here and there and the steps it would run; the programs step names the packages it would install (`installs a, b`, or `by hand: …`) from the new `deps.json` against what is missing here, so Settings → Updates shows them before the update.

**As root** an update runs one thing: the package manager, for programs the new version needs. It lists the command (`root` in the check's JSON) and asks once, before anything moves; a no changes nothing, and with nothing to install there is no question. `may_run` in `update.py` decides:

- In a terminal it asks "Run it and update? [Y/n]", then sudo asks for the password where it needs one.
- In Settings → Updates the command stands under the status with the update button beside it. The click passes exactly those commands on (`--allow=<command>`); should the update find another one by then, it stops unchanged and the page shows the new list.
- Without a terminal (a script, a timer) nobody could answer, so it stops unchanged and names the command. `--yes` is the answer for scripts.

A package that turns out to be missing only during the update is not installed; it is left as "pending". The daily test never updates, and `drift heal` only restarts units, so neither meets the question.

**A checkout without a login** works: git never asks for a user name or password here, neither in the terminal nor in a window, so an origin that wants one is "Could not reach origin".

"What's new" comes from git alone (`whats_new`): `git log --first-parent HEAD..<target>`, a `Merge pull request #N` commit as its title (the body's first line) with the number, a fast-lane commit as its subject; other merges and the commits inside a pull request are left out.

A line `After the merge: <step>` in one of those commits' bodies is a step by hand: `--check` lists it, the update shows it as "Do by hand" after its own steps.

**Releasing** is `drift release` (`bin/drift_lib/release.py`), run by a maintainer who decides that `main` is ready. A merge alone makes none: a maintainer's machine can follow `main` itself with `drift update --main --test` ([PROCESS.md](../../docs/PROCESS.md)).

It fetches, takes the commit of the last full run here (`drift test --last`: the daily run or `drift test --fresh`) and refuses when that run failed, there is none, its record names other code than the commit, the commit is not on `origin/main` or is older than the newest release.

A commit released before is said and left alone.

Otherwise it names the tag by today's date (`.2`, `.3` … when the day has one), makes it annotated ("Drift 2026.12.14"), pushes only the tag (the pre-push hook tests no tag) and writes a GitHub release with `gh release create`: the title "Drift 2026.12.14", the body the merged pull requests' titles since the release before (What's new's list, 40 lines at most).

Without gh, or when it fails, the tag stays pushed and it warns.

`drift release --dry-run` only says what it would tag.

To pin a machine to a tag for a while, or to roll back after a bad change on `main`, check out the tag (parts are links, so the checkout is what runs):

```sh
drift git fetch --tags
drift git checkout v2026.12.14
drift update
```

`drift update` on a pinned machine offers the newest tag and checks it out (the same steps as above); by hand, the same commands with a newer tag update it; `drift git switch main` followed by `drift update` goes back to following the releases (`drift update --main`: `main`'s tip). A checkout does not undo settings that `drift migrate` or a newer version changed (`drift settings restore` lists the versions kept before each write).

### System updates

Drift counts the system's own pending updates itself, so the Updates page ("System updates" card) and the Update News widget show them on every machine, whatever installs them.

The counter is `parts/updates/drift-sysupdates`, started by `drift-sysupdates.timer` (3 min after the Drift session starts, then every 4 hours, `Persistent=`) and by "Check now" (the page, through `systemctl --user start drift-sysupdates.service`, so closing the window does not stop it) or the widget's "Refresh".

It only reads, and never as root:

| Source | Arch | Ubuntu | deps.json |
|---|---|---|---|
| packages | `checkupdates` (syncs a copy of the database as the user, in its own folder) | `apt list --upgradable` (the lists as the system's apt timer last fetched them; their age is `asOf`, from `/var/lib/apt/periodic/update-success-stamp`) | `package-updates` |
| Flatpak | `flatpak remote-ls --updates --columns=ref,name`, one ref and its name a line: the apps by name, runtimes and extensions as a count | same | `flatpak` |
| firmware | `fwupdmgr get-updates --json --no-metadata-check`: the devices with a release (the metadata fwupd already has) | same | `fwupd` |
| restart | the running kernel's `/usr/lib/modules/<release>` is gone | `/run/reboot-required` (why: its `.pkgs`) | |

A program that is not there is left out (no row, no error).

The result is `~/.local/state/drift/updates/system.json`: `checked` (the last try), `ok` (the last try every source answered), per source `count`, `names` (Flatpak: the apps' names, plus `runtimes`, how many runtimes and extensions), `error` and `ok` (when it last answered), `restart` {`needed`, `why`}, `total`, and `command`, the update line "Update in terminal" runs: `drift-sysupdates --upgrade` in `xdg-terminal-exec` runs it (`sudo pacman -Syu` or `sudo apt update && sudo apt upgrade`, then `flatpak update` where Flatpak is, `fwupdmgr update` where firmware waits), counts again and waits for Enter.

A source that fails (no network, a broken mirror) keeps its last count and says since when; doctor warns when one has not answered for 2 days, or when nothing was counted for 2 days (the timer is off).

The Update News widget adds the total to its number (Settings → Bar → Update News → "Pending system updates", not with "Only decisions") and shows the restart only from a count taken after this boot.

**Health and its fixes**. Each problem `drift doctor` names carries its fix where one exists (`report(…, fix=repair(argv…, root=…))` in `bin/drift_lib/common.py`), kept in `doctor.json`; `drift lint` holds every WARN and FAIL of `doctor.py` and `tools.py` to a fix or a `# no-fix: <why>` line.

`drift doctor --fix` runs each fix once, in the order found, names the ones that need root, and checks again.

Settings → Updates shows a "Fix" button beside a problem that has one: a `drift …` fix runs through the page's drift (which asks for a password itself where it needs one), a root command through pkexec; the check runs again after it.

**When something breaks**. `drift logs [unit …] [--since …] [-f]` is the journal of Drift's units since this boot (a part id such as `bar` names its unit); the messages that used to name `journalctl` name it.

`drift report [file]` writes one text file for a bug report: versions, `drift doctor`, the units' states and the last 40 lines of each unit's journal, settings by key only (every string value of settings.json other than a bare option word is cut out, also where a log quoted it).

A unit that fails for good (`drift heal --failed`, from every unit's `OnFailure=`) is said by a notification, or by Hyprland's own notice (`hyprctl notify`) when no notification server is on the bus, which is the case when drift-notifications is the unit that failed.

**A report an agent can read**.

The failure notice has a third action, Copy report: `drift report --for-agent` puts a short Markdown report on the clipboard (`wl-copy`): the failed unit with its result and restarts, the versions, its last 30 journal lines and `drift doctor --json`, under the same cuts as `drift report` and with the home written as `~`.

It opens by pointing the agent to `AGENTS.md`.

`--unit` picks the unit (default: the Drift unit that failed last), `--print` writes it to stdout.

Nothing runs an agent.

## Decisions

A machine follows `main` through its releases: calendar tags on `main`, `vYYYY.MM.DD` for the first of a day, `vYYYY.MM.DD.N` for the Nth (from 2), each on a commit whose full `drift test` passed.

A change reaches a machine that follows the releases with the first release after its merge; a machine that follows `main` gets it at once (`drift update --main --test`).

The old `v0.x` tags stay; a calendar tag is newer than all of them.

The version shown is the release tag without its `v` ("Drift 2026.12.14.3", `drift version`, Settings → Updates); a checkout past it says how many changes later in muted text, only in Settings → Updates ("+4 changes after 2026.12.14.3", `drift version`: "2026.12.14.3 (+4)").

Without any release tag behind it, it is "commit 1a2b3c4 of 2026-01-31 09:30".

There is no CHANGELOG: what changed is the list of merged pull requests, the same one "What's new" shows ([PROCESS.md → What's new](../../docs/PROCESS.md#whats-new)).

**What a branch follows:** the newest calendar release its upstream contains (`releases` in `--check --json`; "following the releases on origin/main").

Newer merges not released yet are counted (`unreleased`: "1 newer change(s) on origin/main not released yet"), never taken.

`drift update --main` follows the upstream's tip instead (the old way, with the test wait above), and so does every branch while its upstream has no calendar release yet: a repository without a release yet is followed at `main` ("no release yet" in `--check` and under Advanced) until the first `drift release`, then through its releases; a checkout that is already past the first one stays where it is until a newer one.

A checkout past the newest release (after `--main`) stays where it is: an update never goes back.

On a machine that tests main, an update to a release the full test has not passed here goes as far as the newest release on the way that passed.

When one does not, it goes back on its own ("Go back to the version before"): `git reset --keep <from>` (pinned: a checkout of it), then install, apply, theme and the restarts the files between the two need, the units that did not come up started again (reset-failed first), the check again and doctor; it exits 1.

Going back never runs deps or migrate: an installed package stays, and settings keys the newer version already carried over stay where it put them (there is no migration backwards); the older version reads its defaults for a key it does not know, until the next update brings them back.

Nothing remembers the commit that failed: the next `drift update` tries it again.
