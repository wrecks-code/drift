import QtQuick
import "../../kit/bar"
import "../../kit/bar/drives.js" as Drives
import "../../kit/bar/units.js" as Units

// drift · Disk Space's data: the drives, which are full, which slots the bar keeps. Shared by
// the pill and the drive list; `refresh()` reads lsblk again (the host calls it when the list opens).
Item {
    id: root

    // DS.read(<stored settings>, defaults.js), done by the host.
    property var conf: ({})

    readonly property int threshold: conf.threshold

    property alias found: scan.found
    readonly property var drives: Drives.merge(found, Drives.readConfig(conf.drives))
    readonly property var byId: {
        const m = {};
        for (const d of drives)
            m[d.id] = d;
        return m;
    }

    // "When above": in at the threshold, out only 2 points below it, so a drive sitting right at
    // the line doesn't come and go with every download.
    property var full: ({})
    function updateFull() {
        const f = {};
        for (const d of drives) {
            const pct = d.fraction * 100;
            f[d.id] = d.mounted && (pct >= threshold || (full[d.id] === true && pct >= threshold - 2));
        }
        full = f;
    }
    onDrivesChanged: updateFull()
    onThresholdChanged: updateFull()

    function shownFor(d) {
        return !!d && d.mounted && (d.show === "always" || (d.show === "full" && full[d.id] === true));
    }

    // Slots for every drive that may show. The id list only changes with the settings, so the
    // pill's Repeater keeps its items (and their motion) across the minutely refresh.
    property var slotIds: []
    function updateSlots() {
        const ids = drives.filter(d => d.mounted && d.show !== "off").map(d => d.id);
        if (ids.join("|") !== slotIds.join("|"))
            slotIds = ids;
    }
    onByIdChanged: updateSlots()

    readonly property bool anyVisible: slotIds.some(id => shownFor(byId[id]))

    // The drives the list offers: every one but a hidden boot partition.
    readonly property var listed: drives.filter(d => d.show !== "off" || !Drives.isBoot(d))

    function valueText(d) {
        return conf.unit === "free" ? Drives.short(d.avail) : Units.percent(d.fraction * 100);
    }

    DriveScan {
        id: scan
    }
    function refresh() {
        scan.refresh();
    }
    // Disks fill slowly; once a minute is plenty.
    Timer {
        interval: 60000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
