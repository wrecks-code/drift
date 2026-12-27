# Login session

Reference for `parts/session/`, `bin/drift-session`, `bin/drift-rescue` (the rescue key), `session/` and `systemd/drift-session.target`. The session files are optional ([INSTALL.md](../../docs/INSTALL.md#a-hyprland-drift-entry-in-the-login-screen)).

Every Hyprland start is a Drift session: `hypr/drift/autostart.lua` runs `drift-session`, which imports the environment into systemd and D-Bus and starts `drift-session.target` (`systemd/`, linked by `drift install`).

## Keys

### The rescue key

`Ctrl+Alt+Delete` (`hypr/drift/binds.lua`) is a command Hyprland runs, so it works while every Drift process hangs: `drift-screenshot stop` (a screenshot selection and its frozen screen), then `bin/drift-rescue`, then `systemctl --user restart drift-polkit` (a password dialog that stops answering). An open launcher, overview, switcher, clipboard, power menu or bar popout takes the keyboard for itself; if its process hangs, no key reaches any window, and the keys typed meanwhile are acted on once it runs again (a word and Return typed into a stopped launcher run a web search after `kill -CONT`).

`drift-rescue` reads `hyprctl layers -j`, kills (SIGKILL, so the queued keys go with it) the process of each mapped layer that holds the keyboard (`drift-launcher` on the overlay level only, Empty Workspace keeps it on the top level; `drift-overview`, `drift-switcher`, `drift-clipboard`, `drift-power`; `drift-bar-popout`, `drift-bar-wifi`, `drift-bar-bluetooth` are the bar's) and restarts its unit without waiting; the layer goes with the process and the keyboard goes back to the window at once. With none of them open it does nothing, so the key does no more than before. A surface that is open and fine is restarted too: the key can't tell a slow surface from a hung one without asking it. `drift-rescue --list` prints what it would end.

## Files and units

That target `BindsTo=graphical-session.target`, so it brings up the graphical session (and what other programs hang on it) and goes down with it. Every Drift unit is `PartOf=` and `WantedBy=drift-session.target`, never `graphical-session.target`: a GNOME login on the same machine starts `graphical-session.target` too, and must start no Drift unit (lint fails on a unit that names it, doctor warns about one enabled under it). The Hyprland-only units also say `ConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE`. If the target fails, `drift-session` logs to the journal (`journalctl --user -t drift-session`); there is no other shell to fall back to.

- **Before the start**, `drift-session` looks for a session left from before: `graphical-session.target` still active with another `HYPRLAND_INSTANCE_SIGNATURE` in the user manager (Hyprland crashed, so its exit never ran). It stops that and takes the old session's variables out; run again inside the same Hyprland it leaves the session alone. Every start clears the failed state of `drift-*` and `cliphist`: the surfaces fail when the compositor goes away under them, and one that kept failing has hit its start limit.
- **A unit that keeps failing**: every restarting Drift unit has `Restart=on-failure` (heal: `always`), `RestartSec=2`, `RestartMode=direct` and `StartLimitBurst=5` in `StartLimitIntervalSec=60`, so a surface that exits on load is given up after about 10 s and stays `failed` (with the old `RestartSec=5` the limit of 5 starts in 10 s was never reached and it restarted for ever). Then its `OnFailure=drift-failed@%n.service` runs `drift heal --failed <unit>`: a critical notification "<Name> stopped" with Restart (reset-failed and restart) and Journal (`journalctl` in the terminal, in its own transient unit). `RestartMode=direct` (systemd 254) is what keeps `OnFailure=` quiet on each restart; without it the notice came at the first crash. When the notification service is what failed, nothing shows it: `drift doctor` FAILs every failed Drift unit with the commands either way.
- **The first login** after a new install also opens the settings app's welcome page, once ([parts/settings](../settings/README.md#settings)).
- drift-heal (the NVIDIA lost-context restarts) runs only where `/proc/driver/nvidia/version` exists; elsewhere doctor says it is not needed.
- **On exit**, Hyprland runs `drift-session stop`: `graphical-session.target` down (`--no-block`, with it `drift-session.target` and every Drift unit) and the variables that name the session (`WAYLAND_DISPLAY`, `DISPLAY`, `HYPRLAND_INSTANCE_SIGNATURE`, `XDG_CURRENT_DESKTOP`, …) unset in the user manager. The D-Bus activation environment keeps them until the next import (dbus-update-activation-environment can't unset).
- **In older versions** the session started a hand-made `~/.config/systemd/user/hyprland-session.target` and eleven units were enabled under `graphical-session.target`. `drift install` moved those enable links to `drift-session.target.wants/` earlier. The hand-made target is the user's file: Drift never removes it, `drift doctor` says to.

**The session files are optional**. What starts Drift is `require("drift")` in `hyprland.lua` (`hypr/drift/autostart.lua` runs `drift-session`), so plain "Hyprland" is a full Drift session. `hyprland-drift.desktop` adds "Hyprland (Drift)" to the login screen, which starts `start-hyprland-drift` from PATH: a plain `exec start-hyprland`, kept so a login screen that remembers the entry still finds it. Both files are installed by hand, on both distros into `/usr/local` ([INSTALL.md](../../docs/INSTALL.md#a-hyprland-drift-entry-in-the-login-screen)). Only where they are installed: `drift setup` installs them again when they differ from the repo, `drift update` lists that as "pending" when one of them changes, and `drift doctor` checks them. Drift's greeter (`parts/greeter`) lists "Hyprland (Drift)" first when it is there, else "Hyprland"; its own `session/drift-greeter` goes with the greeter's copy, not with these.

- Way back when the session is broken: Ctrl+Alt+F2 for a TTY, log in, `loginctl terminate-user $USER`, then back to the login screen (greetd on VT 1, see [Login screen](#login-screen); or GDM). greetd only autologs in once per boot, so a session that dies lands on the login screen, never in a loop.
- `drift doctor`, where either file is installed, checks both are (in a `wayland-sessions/` of the XDG data dirs, on PATH; the entry without the program is a FAIL) and current, that the Hyprland config includes the module, and that hypridle is there.

### Login screen

The login screen is **greetd with tuigreet** (`greetd-tuigreet` on Arch; Ubuntu 25.04 and newer have `tuigreet` in universe), chosen because it needs no compositor: a broken Hyprland, GPU or Quickshell can never take the login away. GDM works too, with GNOME beside it as a fallback session: it lists "Hyprland (Drift)" from `/usr/local/share/wayland-sessions/` without more setup.

`/etc/greetd/config.toml` (edit it by hand; keep a `config.toml.backup-<date>` beside it, and never restart greetd or reboot before reading the file back and a clean `drift doctor`: a broken config means no login):

```toml
[terminal]
vt = 1

[default_session]
command = "tuigreet --time --asterisks --remember --remember-session --sessions /usr/local/share/wayland-sessions:/usr/share/wayland-sessions --cmd /usr/local/bin/start-hyprland-drift"
user = "greeter"

# optional autologin, once per boot; a logout shows tuigreet
[initial_session]
command = "env XDG_SESSION_TYPE=wayland /usr/local/bin/start-hyprland-drift"
user = "<you>"
```

`--remember` keeps the last user and `--remember-session` the last session in `/var/cache/tuigreet`, which the package's tmpfiles entry creates for `greeter`. `--sessions` names `/usr/local/share/wayland-sessions` first, where the optional "Hyprland (Drift)" is installed ([INSTALL.md](../../docs/INSTALL.md#a-hyprland-drift-entry-in-the-login-screen)); tuigreet looks only in `/usr/share/wayland-sessions` without it. `drift doctor` reads the file: a session command whose program is missing is a FAIL.

### Keyring and autologin

With `initial_session` (autologin) no password is typed, so `pam_gnome_keyring` has nothing to unlock the "login" collection with: it stays locked, and the first app that stores a secret (a browser, a mail client, `nm-applet`) opens a gcr password prompt, or its sign-ins are lost. `drift doctor` WARNs when the default collection is still locked a minute after the session came up (it reads only the `Locked` property over D-Bus, no secret).

Two ways out:

- **Type the password once per boot.** Drop autologin (remove `[initial_session]`) and log in through tuigreet, with the PAM lines in `/etc/pam.d/greetd`: `auth optional pam_gnome_keyring.so` after the other `auth` lines and `session optional pam_gnome_keyring.so auto_start` after the other `session` lines. The typed password then unlocks the keyring.
- **Keep autologin, give the keyring an empty password.** In Seahorse change the password of "Login" to an empty one (or delete the collection and create a new "Login" with no password). The secrets are then stored unencrypted on disk, which is acceptable only where the disk is encrypted anyway (LUKS) and nobody else uses the account.

Drift changes neither the PAM files nor the keyring; both are by hand.

## Programs

### Password prompts

Keyring, SSH-key and GnuPG passphrases all ask in one window: the keyring's prompt `gcr-prompter` (deps `gcr-prompter`, started on demand over D-Bus). `gcr-ssh-agent` (gcr 4, a systemd user socket) asks through it for an SSH key's passphrase, and `pinentry-gnome3` (deps `pinentry-gnome3`) for GnuPG. Checked in a nested Hyprland 0.56: a native Wayland window of class `gcr-prompter`, which Hyprland floats and centres as a dialog; `hypr/drift/rules.lua` has a rule for it anyway (and for the pinentries that draw their own window), so a change of its hints does not make it tile.

**SSH agent.** Drift starts none. `hypr/drift/env.lua` sets `SSH_AUTH_SOCK` for the apps started from Hyprland to the first socket that listens: the keyring's (`$XDG_RUNTIME_DIR/gcr/ssh`), OpenSSH's (`openssh_agent`), GnuPG's (`gnupg/S.gpg-agent.ssh`); one set before Hyprland started (systemd's environment, which `gcr-ssh-agent.socket` writes on Ubuntu) or by your own `hl.env` stays. `drift doctor` names the agent that answers on `SSH_AUTH_SOCK` (`ssh-add -l`) and WARNs when none does.


## Tests

`tests/unit/test_drift_rescue.py` checks it against stand-ins.
