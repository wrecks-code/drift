# How work runs

Open work lives in [GitHub issues](https://github.com/wrecks-code/drift/issues); there are no task files. If you want to send a first
change, [CONTRIBUTING.md](../CONTRIBUTING.md) is the short version of this page.

## What Drift is meant to be

- **One desktop, one session.** Drift is everything around the windows in a Hyprland session. There is no mode beside another shell.
- **Two things only:**
  1. **The product is this repository**, the same on every machine. It has no per-machine folders.
  2. **Settings per machine** are not in it. They live in `~/.config/drift/`: `settings.json` (written by the settings app), files
     generated from it (`hypr-settings.lua`, the hypridle config), and `~/.config/hypr/monitors.lua` (written by the Displays page).
- **`~/.config/hypr/hyprland.lua` belongs to the user.** It contains `require("drift")` and below it whatever the user wants. Drift
  owns `hypr/drift.lua` and `hypr/drift/*.lua` (keys, rules, look, workspaces, lid, autostart).
- **Parts:** one folder per part, `parts/<id>/`, with `part.json`, `defaults.js`, `Settings.qml` and for a bar widget `Widget.qml`.
  Built-in widgets and your own drop-ins follow the same contract.
- **Ready tools first.** Drift builds only what does not exist. Every tool is in `deps.json` (`drift deps`), so it can be installed on
  both distributions and swapped later.
- **Arch and Ubuntu are equal targets.** No hard-coded `/usr/bin` or `/usr/local`.

## Two lanes

People run Drift from a checkout of this repository, so `main` must always work. Never edit the checkout the desktop runs from
(`drift version` names it; work in a worktree), never `--no-verify`.

<a id="fast-lane-a-small-fix"></a>

### The maintainer's lane: say it, see it, done

Any size, a settings key, `kit/` and several parts included. No issue, no pull request.

1. Change it in a worktree off `origin/main`.
2. `bin/drift show`: it is on the desktop in seconds, uncommitted edits too. Look, change, `bin/drift show` again. Not wanted:
   `bin/drift show --back`.
3. Commit. The subject is what "What's new" shows ([below](#whats-new)): `<part>: <what changed>` in plain words.
4. `git push origin HEAD:main`, then `bin/drift show` once more: the desktop's own `main` is there too. A rejected push means `main`
   moved: fetch, rebase, push again, never force.

**The careful way**, only where a mistake leaves somebody without a desktop: session start, login and lock screen, install, setup,
uninstall, update, migrations, `deps.json`, `hypr/` (`CAREFUL` in `bin/drift_lib/testing.py`). `drift show` refuses these before they are
on `main`, and the push runs their long tests first, about a minute. A migration is always one of them, also as `migrations` in a part.json.

### Everybody else's lane

1. An issue first, unless it is a small fix. Say in a comment that you work on it.
2. A branch, small commits, a pull request whose body says `Fixes #<n>`. Its title is what "What's new" shows. GitHub runs all tests
   on it; a maintainer merges it.
3. Found new work on the way? A new issue instead of a bigger pull request.

## What is tested when

| When | What | How long |
|---|---|---|
| A push (`hooks/pre-push`) | lint, the quick unit tests, every surface loads | 30 seconds at most |
| The same push, something of the careful way | all unit tests and the self-test too | about a minute |
| Once a day, in the background | everything, on `main` | nobody waits |
| `drift release` | refused without a passed full run and install proof | |
| On GitHub | a push to `main`: lint, unit tests, self-test. Pull requests of others and releases: everything on Arch and Ubuntu | |

A gate that takes longer than its 30 seconds says so: take a suite out of `GATE`, don't get used to it. Details:
[TESTING.md](TESTING.md).

### The daily run

`drift test --daily on` switches on a timer on a machine that develops Drift: once a day, on mains power, not behind a fullscreen
window, only when `main` moved. A red run is a notification, a line in `drift doctor` and `drift test --last`; the next session fixes it.
It holds up no push and no `drift show`.

### Releases

A release is a calendar tag `vYYYY.MM.DD` (the Nth of a day: `vYYYY.MM.DD.N`) that only `drift release` makes, on the commit of `main`
whose full run passed and whose install passed `tests/install/run.py --full` on Arch and Ubuntu. A plain `drift update` follows the newest
release, so people get only tested states ([parts/updates](../parts/updates/README.md)).

### What's new

There is no CHANGELOG. "What's new" in `drift update --check` and Settings → System → Updates comes from git alone: for each pull request
merged into `main` since the running version its title (GitHub puts it on the merge commit's second line), and for each commit pushed
to `main` its subject, newest first. Commits inside a pull request and merges of `main` into a branch are not listed. So a pull request title
(and such a commit's subject) says what changed for the user, in plain words: "Battery warnings at a low and a critical level", not "fix
NotifLink binding". The title is read at the merge: fix it before merging.

A step the user must do by hand after the update (the steps `drift update` derives from the changed files need none) goes into the merge
commit as a line `After the merge: <step>`; "What's new" lists it, and `drift update` shows it as "Do by hand" after its steps. Merge such
a pull request with the title as the body's first line:
`gh pr merge <n> --merge --body "$(printf '%s\n\nAfter the merge: %s' "<title>" "<step>")"`.

### Writing an issue

In English: **Touches** (files and folders), optional **Depends on**, then Why, What, Done when. The forms ask for less; whoever takes
the issue adds the rest.

### What an issue or a pull request must not carry

Everything on GitHub is for anybody to read, and stays readable after an edit.

- No machine's name, no network name, no address, no serial, no title of a private window, no name of an employer or a customer. Say
  "a laptop", "a second monitor", "a Bluetooth headset". `drift report` cuts out the values of your settings; read the rest through before you send it.
- Pictures come from a nested session with made-up content ([TESTING.md → Nested sessions](TESTING.md#nested-sessions)), never from a
  desktop somebody works on.
- `drift gh` (the same arguments as `gh`) checks a text against your own list of words before it is sent
  ([TESTING.md → Hooks](TESTING.md#hooks)).
