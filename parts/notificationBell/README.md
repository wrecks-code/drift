# Notification Bell

Reference for `parts/notificationBell/`.

A bar widget (no service, no helpers, no files of its own: it runs in `drift-bar.service`). It shows how many notifications are unread and whether do not disturb is on; the notifications themselves belong to `drift-notifications` ([Notifications](../notifications/README.md)), which the bar reads through `NotifLink` (a local socket). The bell is on when it is in the bar's layout ([WIDGETS.md](../../docs/WIDGETS.md#the-layout)).

## Settings

**Settings:** `showCount` (the number instead of a dot), `hideWhenEmpty`, `listShown` (how many cards the list is tall, 5 by default; part.json `notificationList` names it, so Super+N without the bell in the bar keeps that height). `middleClickDnd` was removed in a migration: the middle click is fixed.

## Keys

**Clicks:** a click opens the list (`NotifCentre`, from `surfaces/bar/notifications/`); a middle click switches do not disturb; a right click opens the page. `Widget.qml` declares `notificationList`, so Super+N opens this widget's popout; without a bell in the bar the list opens under the right end of the strip ([WIDGETS.md](../../docs/WIDGETS.md#widgetqml)). Opening the list marks everything in it read.

## Files and units

**Files:** `Bell.qml` holds the data as the host hands it in (`session`: unread count, total, do not disturb, `running`), `BellPill.qml` draws the pill, `BellIcon.qml` the bell: lit body with a shaded rim, struck through when muted, a dot for unread, only an outline while the notification process does not answer (the pill is then hollow and a middle click does nothing). `Widget.qml` wires it to the bar.

## Tests

**Tests:** `part.json` names the suite `notifications` (`tests/qml/notify/`), which runs the bell and the list against a stand-in hub; the widget also loads in `barhost` and `bar` with every part ([bar](../bar/README.md)).
