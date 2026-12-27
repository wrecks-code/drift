import QtQuick
import Quickshell
import Quickshell.Services.Notifications

// The notification server (org.freedesktop.Notifications on the session bus), once per
// drift-notifications process. Everything it receives goes to Notifs.
Scope {
    NotificationServer {
        // A reload would hand every open notification in again: they would pop up twice.
        keepOnReload: false
        persistenceSupported: true
        actionsSupported: true
        // A reply field on the cards that offer one.
        inlineReplySupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        imageSupported: true
        onNotification: n => Notifs.receive(n)
    }
}
