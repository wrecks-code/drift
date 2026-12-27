# When something is wrong

Start here, whatever it is. In a terminal (`Super+T`, or a text console with `Ctrl+Alt+F2` when the desktop shows nothing):

```sh
drift doctor -q      # only the problems, each with the command that fixes it
drift doctor --fix   # run those fixes, then check again; what needs root is only named
```

"drift: command not found": the full name is `~/.local/bin/drift`.

## By what you see

| What you see | Look here |
| --- | --- |
| No bar, dock or launcher after logging in | `drift doctor -q`. "Hyprland module is not included": your `hyprland.lua` lacks `require("drift")`; `drift setup` puts it in. A service "has failed": `drift logs bar` (or `dock`, `launcher`) says why, `drift reload bar` starts it again |
| Hyprland does not start, or you land in the login screen again | [INSTALL.md → If the session does not start](INSTALL.md#if-the-session-does-not-start) |
| The keyboard is stuck, a panel or a frozen picture does not go away | `Ctrl+Alt+Delete`. It works while everything of Drift hangs and closes no app |
| A key does nothing, or two things at once | `Super+F1` lists every key and where it comes from. Two entries for one key: yours and Drift's both run; `hl.unbind` one ([HYPRLAND.md](HYPRLAND.md)) |
| A setting has no effect | Your own Hyprland files come after Drift and win. `drift doctor -q` names the option and the file |
| Icons are missing | `drift deps`: the Papirus icons are a package of their own |
| The bar shows no weather | Settings → Region & Location: Drift asks for no weather until it has a place |
| The screen does not go dark or lock | Settings → Screen & Sleep, then `drift deps`: hypridle turns it off, hyprlock locks it. A video or a game holds it back |
| No password dialog when an app needs root | Another one runs beside Drift's; `drift doctor -q` names it |
| Something looks old after an update | `drift doctor -q` names what still runs the old files, `drift reload` loads the new ones |

## Going back

| What | How |
| --- | --- |
| The settings of before | `drift settings restore` lists the last 20 versions, `drift settings restore 1` puts the newest of them back |
| One setting, or all of a part | `drift settings list --changed` shows what differs from Drift's defaults, `drift settings reset driftDock` (with a key behind it: only that one) puts it back |
| The Drift version of before | `drift update --back` |
| Without one part (the dock, the launcher …) | `drift parts off dock`, and `drift parts on dock` to have it again |
| Without Drift | [INSTALL.md → Taking Drift off again](INSTALL.md#taking-drift-off-again) |

## Still wrong

`drift report` writes one text file with the versions, the check and the last log lines. Your settings' values are not in it, and your home folder is shown as `~`, but a log line can hold a window title or a file name: read it through, then attach it to [a new issue](https://github.com/wrecks-code/drift/issues/new/choose).

What bites on particular machines (docks, NVIDIA, Ubuntu's older packages) is in [GOTCHAS.md](GOTCHAS.md#known-quirks).
