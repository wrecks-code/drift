import QtQuick
import "../../kit"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftNotificationBell"
    defaults: D.defaults

    DriftCard {
        title: "Look"
        DriftToggle { page: page; key: "showCount"; description: "How many notifications are waiting, next to the bell" }
        DriftToggle { page: page; key: "hideWhenEmpty"; description: "The bell shows only with notifications or do not disturb on" }
    }

    DriftCard {
        title: "List"
        DriftSegments { page: page; key: "listShown"; description: "The list is as tall as that many; the rest scrolls" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftNotifications" }
    }
}
