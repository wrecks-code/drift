# Password Dialog

Reference for `parts/polkit/` and `surfaces/polkit/`.

Password prompts are Drift's own: `drift-polkit.service` (`surfaces/polkit/`, no settings of its own: the darkening behind it is drift · Appearance's) is the session's polkit agent on Quickshell's `Quickshell.Services.Polkit`.

A request (pkexec, a mount or a setting that needs root) opens the card on the monitor under the pointer with what asks, the password field and a fold-out with the action id and, for pkexec, the program; a wrong password shakes it and says so, Escape, Cancel or a click outside cancel the request in every state (also while an answer is being checked).

Escape and Cancel empty the password field.

## Keys

If the dialog itself ever stops answering, `Ctrl+Alt+Delete` (Hyprland runs `drift-screenshot stop`, which ends a screenshot selection and its frozen screen, `drift-rescue` for the other surfaces, see [parts/session](../session/README.md#the-rescue-key), then `systemctl --user restart drift-polkit`, so it needs nothing from the dialog's process) ends the request; the compositor's close keys can't, the dialog is a layer, not a window.

## Files and units

Each close says how in the journal (`drift-polkit: closed by Escape`, `Cancel`, `a click outside`), so a dialog that seemed stuck can be told from one that never got the key.

## Programs

polkitd takes one agent per session, the first to register: `drift doctor` fails while another one runs (hyprpolkitagent, the GNOME or KDE agent) or holds the session (`qs -c polkit ipc call polkit registered`).

## Tests

`tests/qml/polkit/windows.qml` checks it on three offscreen monitors with real keys and clicks, `tests/qml/clipboard/windows.qml` and `tests/qml/power/windows.qml` the same for the clipboard and the power menu (a click on another monitor closes, a toggle during the exit animation runs nothing; `StandInOverlay.qml`, kit's Overlay with plain windows, is written beside the test by `overlay_stand_in` in `bin/drift_lib/testing.py`).

## Decisions

Nothing waits on polkit to let you out: the card leaves at once; a request that does not confirm the cancel within 3 s is let go and a notification says so; an answer typed before the system asks is sent when it asks, and one without a verdict within 15 s frees the field again with a line that says so.
