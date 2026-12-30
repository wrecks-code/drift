# Home Assistant

Reference for `parts/homeAssistant/` (settings id `driftHomeAssistant`, shown on the Notifications page).

Your Home Assistant's notifications on this desktop, as its phone apps get them. This machine becomes a device of the [Mobile App integration](https://www.home-assistant.io/integrations/mobile_app/) every Home Assistant has; an automation reaches it with `notify.mobile_app_<this machine's name>`, which the page shows. Nothing is added to Home Assistant, and no push server is asked.

## Settings

Off until an address and a long-lived access token are entered (in Home Assistant: your profile → Security → Long-lived access tokens). They are checked at once; then address, token and the registration are one entry in the keyring ("Drift: Home Assistant"), not in `settings.json`, not shared by `drift settings sync`, never printed. "Disconnect" removes them; the device stays in Home Assistant until you delete it there, and connecting again takes it over.

### What it understands

| In the message | Here |
|---|---|
| `title`, `message` | the notification; it goes through Drift's own server, so popups, list, rules and do not disturb apply to the app "Home Assistant" |
| `data.tag` | replaces the open notification with the same tag |
| `message: clear_notification` with `data.tag` | closes it and takes it out of the list |
| `data.actions` | a button each; pressed, Home Assistant gets the event `mobile_app_notification_action` with `action` and `tag`. `uri` opens instead; `REPLY` or `behavior: textInput` is a reply field (`reply_text`) |
| `data.clickAction`, `data.url` | what a click opens in the browser: a page of Home Assistant (`/lovelace/x`) or a web address. What only a phone can open is left out |
| `data.timeout` | closes it after so many seconds |
| `data.channel: alarm_stream`, `data.push.interruption-level: critical` | critical; `importance: low` or `min` is low |

Other orders to a phone (`command_…`, `request_location_update`, `TTS` …) are ignored. Pictures and sounds of a message are not fetched.

**While this machine is off or asleep** Home Assistant has nowhere to send to: the action fails ("not connected to local push notifications") and the message is not kept. In an automation give this machine's step `continue_on_error: true` and put it after the others.

### Your Discord call

"Tell it about your Discord call" (`call`, off by default) needs [Voice Call](../voiceCall/README.md) in the bar with its Discord plugin. This machine's device in Home Assistant then has two sensors, "In a call" and "Muted in the call": yes or no, never who with. A mute by Sound's "While an app records" is not your own and doesn't count. Switched off, both are unknown there.

The message `command_mute_call` mutes you in the call and shows nothing. Without a call it does nothing. `command_unmute_call` takes back a mute that came this way and no other: not your own, and not the one while an app records. An automation can so mute you when the door opens and unmute you when it closes, and a lamp can show that you are muted.

### What plays here

`command_pause_media` pauses every player that is playing on this machine (a video in the browser, mpv, music), `command_resume_media` lets go on what was paused this way. It leaves alone what you paused yourself, what you started again in between, and what has been paused for more than ten minutes. A video in a browser counts as the browser shows it to the desktop: one per browser. Both show nothing and need no switch.

## Files and units

- `drift-home-assistant.service` runs `drift-home-assistant`, only while `~/.local/state/drift/home-assistant/connection.json` exists (this machine's name there, nothing secret).
- One WebSocket, one ping a minute. Lost, it is opened again after 2, 5, 10, 30 and then every 60 s, and at once when the network or the machine comes back; before sleep it is closed. A refused token ends the attempts: Home Assistant counts each as a failed login.
- `$XDG_RUNTIME_DIR/drift/home-assistant/`: `status.json` (`{"connected", "problem"}`, for the page) and `open.json` (tag and buttons of the open notifications, so they still work after a restart of the service).
- A locked keyring is not asked for its password; the service looks again every 30 s.

## Tests

`tests/unit/test_home_assistant.py`: the real program against a stand-in Home Assistant and notification server on a private bus, with the keyring in a file.
