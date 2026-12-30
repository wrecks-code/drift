# Voice Call

Reference for `parts/voiceCall/`.

The Discord call you are in. **Pill**, only during a call: everybody's face, yours first; who talks is bright and has a ring. While you are muted a struck-out microphone stands before them, while deafened struck-out headphones. A middle click mutes. `qs -c bar ipc call bar deafen` deafens and back, for a key of your own; `… bar mute` mutes and never unmutes. **Popout**, in the shape of the volume icon's: on top your picture, the channel and round buttons for Mute, Deafen and Leave, under it a pill per person that is how loud they are here. The ring says who talks, a mark on the picture who is silent; a click on the picture silences that person for you alone, another brings the volume back.

## Settings

The page (Voice Call in the settings app) and its keys in `driftVoiceCall`:

- Discord: whether a client is connected and, until then, the plugin's address.
- `faces`: `everyone` or `talking` (only who talks). With nobody talking, or with Behaviour → Show "Compact", your microphone stands alone.
- `most`: how many faces the pill has at most; "+3" says how many more there are, and whoever talks takes a silent one's place.

## Files and units

- `discord/plugin.js` and `plugin.json`: a plugin for [Shelter](https://github.com/uwu/shelter), the mod built into Legcord. It is added once by the address `http://127.0.0.1:47816/` and switched on in Discord's settings. It reads Discord's own stores and dispatches its actions. Shelter loads it anew at Discord's start when `hash` in `plugin.json` has changed.
- `$XDG_RUNTIME_DIR/drift/voicecall/status.json`: whether a client is connected, whether you are in a call and whether you muted yourself; for the settings page and [Home Assistant](../homeAssistant/README.md).

## Programs

`drift-voicecall` runs while the widget is in the bar, started by `kit/services/DiscordCall.qml`. It serves the plugin, takes what it says (`POST /state`) and sends it the user's wishes (`GET /events`). It listens on 127.0.0.1 and refuses every web page but Discord's: [NETWORK.md](../../docs/NETWORK.md#what-listens).

## Tests

- `tests/unit/test_voicecall.py`: the program with a stand-in client.
- `tests/qml/bar/shell.qml`: the pill and the popout with a stand-in call.
- `tests/unit/voicecall.test.mjs`: the pill's faces, and the plugin with stand-in Discord stores.

## Decisions

- A plugin, because nothing else can say who talks: Discord gives its local RPC's voice part only to approved apps, and Legcord's D-Bus actions only toggle (#15).
- An open microphone is Privacy Indicator's to show, a muted one this pill's: Privacy Indicator leaves Discord's out while you are muted there, so the two never say the opposite.
- Sound's "While an app records" presses Discord's own mute too, without its sound, so the others in the call see it. Without the widget the microphone still goes silent, only the button stays.
- The program's name has 15 characters, the kernel's limit: `drift update` finds the running one by it and restarts the bar when it changed.
- A pill goes to 200% as in Discord, so 100% is half full, and it holds there.
