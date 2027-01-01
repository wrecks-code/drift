import QtQuick
import Quickshell
import "kit/qs"

// drift · Notifications as its own process (drift-notifications): the notification server, its
// popups and the list behind the bell, so a bar restart or crash loses nothing. The Drift bar
// draws the bell and the list through NotifHub.
SurfaceShell {
    NotifServer {}
    NotifPopups {}
    NotifDecks {}
    NotifHub {}

    // qs -c notifications ipc call notifications …: `drift reload`, and scripts (the bar talks
    // through NotifHub, the keys through the bar).
    SurfaceIpc {
        target: "notifications"
        function toggleDnd(): void {
            Notifs.toggleDnd();
        }
        function setDnd(on: bool): void {
            Notifs.setDnd(on);
        }
        function clearAll(): void {
            Notifs.clearAll();
        }
        function unread(): int {
            return Notifs.unread;
        }
    }
}
