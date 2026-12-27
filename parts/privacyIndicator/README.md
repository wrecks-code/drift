# Privacy Indicator

Reference for `parts/privacyIndicator/`. Screenshots and screen recording (keys, files, settings) are in [Screenshots](../screenshots/README.md).

## Decisions

### What counts as shared

The screen counts as shared (`kit/services/Privacy.qml`, the privacy pill and "On while the screen is shared") for a PipeWire stream reading another video stream (the portal's screen cast, a window share included) or a Hyprland **monitor** capture lasting over 1.5 s (`screencastv2`).

Window captures from Hyprland are left out: those are the shell's own previews (side card, switcher, overview), and their stop event names the window's title of that moment, so a title that changed during the capture left the entry open for good.

A screenshot and its frozen screen are a 0.5 s monitor capture and never count; an unplugged monitor takes its open capture along.

Hyprland reports a monitor capture as stopped 500 ms after its last frame, and a frame only comes when the monitor repaints, so a stream of a still screen (Sunshine) stopped and started with every change and the pill came and went.

So while a monitor has a capture open, and for a second after its stop event, Privacy puts a 1 px layer on it (`kit/services/CaptureFrames.qml`, namespace `drift-privacy-frames`, no input) that repaints every 400 ms: a client still capturing gets its next frame and the capture goes on; a counted capture ends when no frame came for that second.

Region captures (wf-recorder's) do not count, as before.

Idle and locking go by input only, so the repaint holds neither off; with the monitor off (DPMS) nothing is drawn, no frame comes and the pill clears after that second.

While a share holds notifications back, the toggle (bell middle click, Quick Settings) turns that off too instead of switching the real do not disturb on, and the bell's list says so with "Show notifications anyway"; both last until the share ends.
