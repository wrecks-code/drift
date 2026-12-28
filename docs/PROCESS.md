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

People run Drift from a checkout of this repository, so `main` must always work. Never work on `main` itself, never in the checkout the
desktop runs from (`~/Projects/drift` in these pages; use a worktree), never `--no-verify`.

- **[The issue lane](#issue-lane-everything-else)**: an issue, a branch, a pull request. Every change from a fork, and everything that is not small.
- **[The fast lane](#fast-lane-a-small-fix)**: a small fix straight to `main`, for maintainers.

The hooks (`hooks/`, on via `drift install`, which sets `core.hooksPath`; in every worktree too) hold both lanes:
**pre-commit** runs `drift test --staged`, lint and the suites of the staged files (a file no rule maps runs everything);
**pre-push** runs `drift test --changed`, lint and the suites of the files the pushed branch changes since `origin/main`, once on its
tip. Both run on a clean copy of what is committed, not the working copy, so a file never added fails the push. `drift test` by hand
runs everything on the working copy. Details: [TESTING.md → Hooks](TESTING.md#hooks).

**Two gates**, in both lanes:

1. **The push gate** (pre-push): the suites of what changed, from a few seconds for a docs change to about a minute for a change in
   `kit/`. Code that passed is not tested twice: the push skips a tree the commit gate passed. A suite that fails there runs once
   more, alone, with lint: passing then lets the push through with `WARN flaky: <suite>: <check>` and a line in
   `~/.local/state/drift/flaky.log`; failing again refuses it.
2. **The full gate on `main`**: `drift test --fresh`, the full suite on a clean copy of `origin/main` as merged. It catches what the
   push gate does not run: a suite no changed file maps to, two merges that only break together. When it is red, that is fixed before
   anything else is merged. On a machine with the daily run on, a push to `main` starts it in the background, and nobody waits for it.
   `drift update --test` (Settings → Updates: "Test and update") runs the same and updates to exactly the
   commit that passed.

**The full gate on push, for a risky change:** `DRIFT_FULL_GATE=1 git push …` (or `drift test --commit HEAD` before the push). Expected
when the change touches what breaks the session or the update rather than one surface: `systemd/`, `session/`, `hypr/`, `deps.json`,
the install, update and migrate code (`bin/drift_lib/install.py`, `update.py`, `migrate.py`), a migration, the hooks. And in the fast
lane for anything more than one part or surface.

**The install proof** (`tests/install/run.py`, fresh Arch and Ubuntu containers) is no gate for a merge. It runs after a change to the
install, setup, uninstall, `deps.json` or the README's install block, and with `--full` before a release:
[TESTING.md → The install proof](TESTING.md#the-install-proof).

### On GitHub

`.github/workflows/test.yml` runs lint and the suites on a clean Ubuntu and a clean Arch for every pull request and after every push to
`main`: it sees what a machine with everything installed hides. A pull request's code runs there with a token that can only read, and
without secrets; the first run of a new contributor waits for a maintainer's yes. A red run is looked at before the merge. It comes on
top of the two gates and replaces neither: it has no graphics card and no session.

### The daily run

`drift test --daily on` switches on a local timer, for a machine that develops Drift (off everywhere else). Once a day, on mains power, not
while a fullscreen window has the focus, and only if `origin/main` moved since its last run, it runs the full `drift test` on a clean
copy of `origin/main`, offscreen and at idle priority. A push to `main` from that machine starts it at once. A green run stores the tree it tested (`~/.local/state/drift/test-passed`), so
after `drift update` doctor knows that code passed.

A red run is a bug in `main`: a notification names the failing suites and the log, `drift doctor` and Settings → Updates show a WARN,
`drift test --last` prints it.

### Releases

A release is a calendar tag `vYYYY.MM.DD` (the Nth of a day: `vYYYY.MM.DD.N`) that only `drift release` makes, on the commit of `main`
whose full run passed and whose install passed the full install proof on Arch and Ubuntu, refused on any other. A plain `drift update` follows the newest release, not `main`'s tip, so people get only
tested states ([parts/updates](../parts/updates/README.md)). `drift update --main --test` follows `main` instead, for whoever checks
the merges.

### Fast lane: a small fix

For maintainers, who can push to `main`: one part or one surface, a few lines, nothing to do after it but `drift reload <part>`. No
issue, no pull request.

1. A branch `fix/<slug>` in its own worktree off `origin/main`.
2. The fix, committed. Its subject is what "What's new" shows ([below](#whats-new)): `<part>: <what changed>` in plain words. Several
   small fixes may share one push, each its own commit.
3. `drift lint` and the suites the change touches pass in the worktree.
4. `git fetch origin`, `git rebase origin/main` if `main` moved, then `git push origin HEAD:main`. A rejected push means `main`
   moved: rebase and push again, never force.

**Not for the fast lane**, whatever the size:

- a settings key added, renamed or removed (a `defaults.js` key, a store id);
- a migration (`bin/drift_lib/migrate.py`, anything `drift migrate` must do);
- the update path (`bin/drift_lib/update.py`, `drift update`, Settings → Updates);
- the session start (`session/`, `bin/drift-session`, `systemd/`, `drift-session.target`);
- anything in `hypr/`;
- more than one part or surface, or `kit/` (every surface loads it), `deps.json`, the hooks, the tests' runner or CI;
- anything that needs a step after the merge other than `drift reload <part>`;
- anything you are unsure about.

### Issue lane: everything else

1. Look at the issue's **Touches** line (the files it will change) and **Depends on** line. If an issue labelled `in progress` shares
   files with it, take another one.
2. Say that you work on it, in a comment. Who can set labels adds `in progress`.
3. Work on a branch `issue/<n>-<slug>`, small commits.
4. When its **Done when** list holds: update the docs it names, merge `origin/main` into the branch if it moved, push, and open a pull
   request whose body says `Fixes #<n>`. Its title is what "What's new" shows ([below](#whats-new)). GitHub runs lint and the tests that
   need no desktop on it; a maintainer merges it.
5. Found new work on the way? Open a new issue instead of growing this one.

After the merge, whoever checks `main` on a desktop runs `drift update --main --test`. Never `git pull` in the checkout the desktop
runs from: the next `drift update` then sees nothing new and skips the steps the change needs.

### What's new

There is no CHANGELOG. "What's new" in `drift update --check` and Settings → System → Updates comes from git alone: for each pull request
merged into `main` since the running version its title (GitHub puts it on the merge commit's second line), and for each fast-lane
commit its subject, newest first. Commits inside a pull request and merges of `main` into a branch are not listed. So a pull request title
(and a fast-lane subject) says what changed for the user, in plain words: "Battery warnings at a low and a critical level", not "fix
NotifLink binding". The title is read at the merge: fix it before merging.

A step the user must do by hand after the update (the steps `drift update` derives from the changed files need none) goes into the merge
commit as a line `After the merge: <step>`; "What's new" lists it, and `drift update` shows it as "Do by hand" after its steps. Merge such
a pull request with the title as the body's first line:
`gh pr merge <n> --merge --body "$(printf '%s\n\nAfter the merge: %s' "<title>" "<step>")"`.
A fast-lane commit never needs one (else it is not for the fast lane).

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
