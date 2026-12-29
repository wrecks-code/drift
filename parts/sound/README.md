# Sound

Reference for `parts/sound/`.

A settings page (`host` `settings`) plus three pieces that run elsewhere. No service of its own, no helper, no files written; `needs` is `pavucontrol` (the "Volume Control for the rest" button).

## Settings

The page changes the system's audio through the kit's `Audio` service (PipeWire): which output and input play, volume, and, under Advanced, the devices Drift's lists leave out (`hiddenOutputDeviceNames` and `hiddenInputDeviceNames` in `~/.local/state/drift/session.json`, via `DriftSession`, not in `settings.json`). A card lists the system sounds and the apps that play or record now, one row each with its own volume; Quick Settings' sound pages show the apps too.

**System sounds** (`kit/services/SystemSounds.qml`) are the notification sound and what other programs play with PipeWire's role Notification (PulseAudio's `event`). WirePlumber keeps their volume (pavucontrol's "System Sounds", metadata `route-settings`), so there is no setting of Drift's for it; a change plays the message sound once. The timer's alarm is none of them: it stays loud.

**Settings** (`driftSound`, `defaults.js`): `switchToBluetooth`, `outputSwitch`, `inputSwitch`, `whileRecording`. `outputSwitch` is `[{name, label, input}]` in the user's order (`input` is the source that goes with the output), `inputSwitch` `[{name, label}]`. `migrations` move the old `driftQuickSettings.audioSwitch` here.

**Bluetooth switch.** `BluetoothSwitch.qml` is created once in `surfaces/bar/shell.qml`, not per monitor, because the bar is always there. `bluetoothSwitch.js` holds the rules: WirePlumber ranks the configured default 30000 above any device's own priority, so a headset that connects later never wins; Drift makes it the default and puts back what played before when it has been gone for `GRACE_MS`. A device picked meanwhile wins. The microphone follows only in calls mode. Only nodes Quickshell types as audio count, since `…/Internal` loopback nodes once became "the new microphone" and were refused. The same component keeps `recentOutputs` in `session.json`.

**While an app records.** `QuietMics.qml`, created beside it, mutes the recording streams of the apps that go silent while one that silences others records, whatever the app is; the microphone itself stays on. `whileRecording` is `[{key, name, role}]` (`leads` or `quiet`), empty by default. The rules are `quietMics.js`: only a mute of its own is taken back, and `quietMics` in `session.json` says which are, because WirePlumber remembers an app's mute past its call and puts it on the next stream a moment after it starts (hence `SETTLE_MS`). `recordingApps` there is what the page offers. The app itself does not know: its own mute button does not change. The privacy pill shows a struck-out microphone meanwhile.

**Quick switch.** `quickSwitch.js` decides where a click on the volume icon in Quick Settings goes (the picked outputs that are connected, else the two used last) and which microphone comes along, and the cycle of the microphone icon. `parts/quickSettings/Status.qml` applies the result; the page builds its list rows from the same file: one list, each output with its switch and, while it is on, the microphone that comes along inside its row.

Other users: `kit/services/Audio.qml` (comment on devices that appear later), the OSD page and Quick Settings link here; the settings button in the volume icon's popout (its right click) opens this page.

## Tests

**Tests:** `tests/unit/bluetoothswitch.test.mjs` (fake nodes named as PipeWire names them), `tests/unit/quickswitch.test.mjs`, `tests/unit/quietmics.test.mjs`; `tests/qml/settingsapp/shell.qml` opens the page; `tests/qml/bar/shell.qml` the right click.
