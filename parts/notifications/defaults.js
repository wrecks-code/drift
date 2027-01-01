.pragma library

// drift · Notifications: every setting and its default. Read by the settings page,
// drift-notifications (surfaces/notifications/Config.qml as conf), the bar's list (NotifLink) and
// the tests; nowhere else may repeat a default.
var defaults = {
    monitors: "focused",
    position: "topRight",
    offset: 0,
    follow: true,
    cardStyle: "app",
    size: "normal",
    timerStyle: "water",
    timeoutNormalSeconds: 8,
    timeoutCriticalSeconds: 0,
    appTimeouts: true,
    overFullscreen: "critical",
    sound: true,
    quietWhileMedia: true,
    dndAllowCritical: true,
    dndWhileSharing: true,
    quietHours: "off",
    quietFrom: "22:00",
    quietTo: "07:00",
    historyDays: 7,
    keepAfterRestart: true,
    groupApps: false,
    rules: []
};
