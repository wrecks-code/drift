# Text File

Shows a text file and follows it: the first line is the pill, the whole text the popout, with a button that opens the file. An empty or missing file takes the pill off the bar.

What to learn from it: `LiveFile`, which tells when a file changed, so nothing has to look at it again and again; and a file of the widget's own (`TextSource.qml`) that the pill and the settings page share.

## Settings

- `path`: the file. `~/` is the home folder; a name without a `/` in front is a file in the widget's own folder, by default its `note.txt`.

## Programs

`xdg-open`, for the button.
