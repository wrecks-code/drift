# Notifications

Reference for `parts/notifications/` and `surfaces/notifications/`.

Drift's own notification server (`org.freedesktop.Notifications` on the session bus), its popups and the history behind the bell, in a process of its own (`drift-notifications.service`, `qs -c notifications`), so a bar restart or crash loses nothing. The bar draws the bell ([Notification Bell](../notificationBell/README.md)) and the list; Super+N opens it ([bar](../bar/README.md)).

## Settings

**Popups:** one window per monitor, mapped only while a popup shows there, never with the keyboard. Position and offset are in `popups.js`, lined up with the bar through `kit/qs/bar-geometry.js`; at the bottom they sit "Distance from the edge" above the dock while it shows on that monitor (`DockRoom`, `parts/dock/DockRoom.qml`). On the Top layer, which Hyprland draws under fullscreen; popups allowed over fullscreen (`overFullscreen`, critical by default) use the overlay layer, the others wait in the list. "Time left as" (`kit/qs/TimeFill.qml`, `timefill.frag`, shared with the OSD, the timer and the power menu's hold) is water, light, tint, a bar or nothing; with "Reduce motion" it drops in steps.

**Bottom centre** (`position: "bottom"`) is a stack of its own (`NotifDeck.qml`, windows in `NotifDecks.qml`): the newest in front and as wide as what it says, the ones before it as edges behind, their time held until they come forward; under the pointer it opens upwards. With "Show on" the focused monitor and "Comes along to another monitor" (`follow`) it flies to the monitor you change to: every monitor on the way draws its part of one path across the desktop (`Flight.qml`). It stays where it is under the pointer, while a reply is open and when a fullscreen window is there; with "Reduce motion" it changes over at once.

**Reply and grouping:** the server offers `inline-reply`; a notification with that action shows a Reply button on the popup and in the list, and its field sends on Enter (`Notification.sendInlineReply`) and closes on Escape. While the field is open the popup window takes the keyboard (`OnDemand`) and the popup stays. "Group by app" (`groupApps`) is off by default (`drift migrate` removes the old `groupByApp`, so machines that had it on start off too). On, it groups an app only from 3 notifications on (`GROUP_FROM`): the popup that would be the app's third replaces its shown ones and counts them ("2 more"); in the list the app's newest stands for the others, with the edge of a stack under it and the count, which opens them in place (`grouped()` in `kit/services/notifications.js`, `tests/unit/notifgroups.test.mjs`). The others stay rows folded to no height and slide open and closed.

**Taken back:** one the app closes stays in the list, read-only. With the hint `x-drift-withdraw` (true) it leaves the list too: Home Assistant's `clear_notification`.

**Do not disturb:** timed or until switched off; also while a screen is shared (`dndWhileSharing`, from the privacy service), unless "Show notifications anyway"; and during quiet hours (`quietHours` off/daily/weekdays, `quietFrom`, `quietTo`, `quiet.js`), which the toggle skips until they end (`quietSkipEnd` in `state.json`). What it held back stays in the list.

## Files and units

**Bar link:** `NotifHub.qml` serves `$XDG_RUNTIME_DIR/drift-notifications.sock` (`$DRIFT_NOTIFICATIONS_SOCKET` overrides it): the list and do not disturb as one JSON line on connect and on every change; the bar answers with what the user did. The lists open in a bar count only while it is connected, so a bar that dies with its list open does not hold the popups back. Details: [signals](../../docs/PARTS.md#signals-between-parts).

**Files:** `~/.local/state/drift/notifications/history.json` and `state.json` (do not disturb, until when). The history holds chat text and one-time codes, so the folder is 0700 and the files 0600 before they are read or written.

**Unit:** `bo_reuse=0`; on systemd 260 or newer a `memory-thp.conf` drop-in ([MEMORY.md](../../docs/MEMORY.md)).

## Programs

IPC `qs -c notifications ipc call notifications reload|toggleDnd|setDnd|clearAll|unread`.

An app that gives only its desktop id as its name (a Flatpak, Electron) shows by its desktop entry's name (`AppLookup.shownName`, kit/qs), in the popups and the list; the history keeps what it said, and a rule on the app takes either.

The sound is `pw-play` of the sound theme (`message.oga`, `message-new-instant.oga` for critical), unless the app sends `suppress-sound` or its own file; as loud as System sounds is set in Sound or in the volume icon's popout (`kit/services/SystemSounds.qml`); `quietWhileMedia` stays silent while a player plays.

## Tests

**Tests:** the suite `notifications` (`tests/qml/notify/`: server, popups, hub and the bar's list on a private bus; `reload.qml` the bar reloading while the hub goes away), `tests/unit/notifpopups.test.mjs`, `notifforward.test.mjs`, `notifmarkup.test.mjs`.


## Decisions

`keepOnReload` is false: a reload would hand every open notification in again and pop it up twice.
