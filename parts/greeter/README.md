# Login Screen

Reference for `parts/greeter/`, `surfaces/greeter/`, `session/drift-greeter` and `bin/drift_lib/greeter.py`.

**What it is:** greetd's greeter on a machine that logs in through greetd. A machine with another login screen (GDM) keeps it: nothing here runs there, `drift setup` and `drift doctor` only look when `/etc/greetd/config.toml` exists. Autologin (`initial_session`) stays as it is; the greeter shows after a log out and when there is none.

## Settings

**What it shows:** the wallpaper of the desktop (a small copy stretched: blurred without a shader) under a dimmed layer, the clock and date as the bar writes them, and a card: every person who can log in (`/etc/passwd`, uid 1000 and up with a login shell; the AccountsService picture or the first letter), the password field, a line with what went wrong ("Wrong password", or greetd's own text, never by colour alone; the card shakes unless Reduce motion is on) and the session pill (`wayland-sessions/*.desktop` in `/usr/local/share` and `/usr/share`, Drift's first; a tap takes the next).

A question PAM asks after the password (a second factor) shows above the field and the field answers it; an info message shows there too.

Bottom right: suspend, restart and power off, each on the second press within 4 s (`systemctl`, which logind allows the greeter's active session).

## Files and units

It remembers the last person and session in `/var/cache/drift-greeter/state.json`; nothing else is written, the password goes to greetd only.

The greeter user can't read a home, so `drift greeter install` copies the greeter, the kit (links followed) and the look there: `look/drift/settings.json` (only `driftStyle` and the clock format of `driftRegion`), `colors.json`, the wallpaper and `greeter.json` naming it, and fonts the style uses that live in the home (`fonts/`, loaded with FontLoader). The look stays as it was copied until the next install: a new wallpaper or colours show at the login screen after `drift greeter install` (or `drift setup`, which runs it when the checkout's greeter is newer than the copy).

`VERSION` holds the git trees of `surfaces/greeter`, `kit` and the script; `drift doctor` compares it with the checkout.

Back for good: `drift greeter off` from a text console (Ctrl+Alt+F2) puts `/etc/greetd/config.toml.drift-backup` back (sudo asks). greetd reads its config when it starts: a change shows from the next boot (`sudo systemctl restart greetd` ends the running sessions).

**Root:** `drift greeter install` runs one script through sudo (pkexec without a terminal): the copy into `/usr/local/share/drift-greeter` (whole, so nothing old stays), the script into `/usr/local/bin`, `/var/cache/drift-greeter` owned by the greeter user, the config kept once as `.drift-backup` and its `[default_session] command` set to `drift-greeter` (every other line as it was).

## Programs

**How it runs:** greetd's `default_session` is `drift-greeter` (`session/drift-greeter`, installed to `/usr/local/bin`), run as the `greeter` user: `cage -s -- qs -p /usr/local/share/drift-greeter/shell.qml`, one fullscreen window (cage shows one output; on several monitors the one cage picks).

**When it fails:** `drift-greeter` runs the login screen of before when cage or qs is missing, the copy is gone or the greeter ends with an error: its command was kept in `/usr/local/share/drift-greeter/fallback` at install (`tuigreet …` on the desktop), greetd's own `agreety` without one. So a broken greeter still leaves a text login.

`--dry-run` prints the script; a sandbox (`DRIFT_HOME`) only prints it.

## Tests

**Tests:** `tests/unit/greeter.test.mjs` (users, sessions, Exec words, the failure text), `tests/unit/test_greeter.py` (the config edit, the copy, the doctor check, setup's step), `drift test greeter`: the surface offscreen against a stand-in greetd on a socket (`tests/qml/greeter/fake_greetd.py`): a wrong password says so and clears the field, a second factor is asked, the right one starts the session picked with its command, the person and session are remembered, a power button runs on the second press only. A real login through greetd is a live check on the desktop.
