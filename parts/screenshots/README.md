# Screenshots

Reference for `parts/screenshots/` (the settings page), `bin/drift-screenshot` and `bin/drift-record`.

The recording's privacy pill is [Privacy Indicator](../privacyIndicator/README.md).

## Settings

The page's settings (`driftScreenshots`): "After a screenshot" (`afterShot`) and "Record sound" (`recordSound`); both came from the Privacy Indicator's store.

## Keys

The keys are bound in `hypr/drift/binds.lua` and come with the bar.

Print takes a region or a window, Ctrl+Print the focused monitor, Alt+Print the focused window; each does what Settings → Screenshots → "After a screenshot" says (`afterShot`: `copy` by default, `save`, `both`; a file goes to `~/Pictures/Screenshots`).

The screen recording (`bin/drift-record`) uses the same keys with Shift: Shift+Print a region (also Super+Shift+R), Ctrl+Shift+Print the monitor, Alt+Shift+Print the window; the same key again or a click on the privacy pill stops it, the file goes to `~/Videos/Recordings`.

Super+Shift+C is the colour picker (`drift-screenshot color`): hyprpicker freezes the screen, a click puts the colour's hex value on the clipboard and a notification shows it; Esc, the key again, Ctrl+Alt+Delete or 30 s without a click end it like a selection.

Super+Print copies the text of a region (`drift-screenshot text`): the same selection as Print, then tesseract reads it and the text goes to the clipboard ("Copied 3 lines", or "No text found" with the clipboard left alone); the picture is never kept.

Esc, a right click, any screenshot key pressed again, Ctrl+Alt+Delete or 30 s without a choice end the selection and the freeze (a notification says when the time ran out); a recording's region selection ends the same ways.

**Ctrl+Alt+Delete is the one rescue key**: Hyprland runs `drift-screenshot stop` (every slurp and hyprpicker of the user goes, a recording's selection too), then `drift-rescue` (a hung surface that holds the keyboard is ended and its unit restarted, [parts/session](../session/README.md#the-rescue-key)) and then restarts `drift-polkit`; it needs no Drift process to answer.

## Files and units

Copy only keeps no file: the capture is a temporary file in the runtime dir, and its notification has "Save", which moves it to `~/Pictures/Screenshots` (named by when it was taken) and then says so with the buttons of a saved one. Not saved, it is removed by the first screenshot an hour later, once its notification is gone from the list.

A `grimblast.lock` left by a killed grimblast is removed, otherwise every later screenshot would silently do nothing.

## Programs

The notification of a saved screenshot has "Open" and, with satty installed (optional, `drift deps` lists it), "Edit": satty opens the picture, saving there writes the same file, and once satty closes with the file changed (and the shot is copied at all) the clipboard gets the edited picture.

tesseract and its English data are optional in `deps.json` (`drift deps` lists them); without tesseract the key says what to install. It reads English plus the language of the dates (Region & Location) when that follows the system and its data is installed (`tesseract-data-deu` on Arch, `tesseract-ocr-deu` on Ubuntu, …).

Print freezes the screen while you choose a region: `bin/drift-screenshot` starts hyprpicker itself and ends it by its pid when the selection ends, so the frozen picture never outlives it.

While the password dialog is open (a `drift-polkit` layer is mapped and holds the keyboard) nothing is frozen: the region comes from the live screen and the notification says so.
