import QtQuick
import "../qs"
import "drives.js" as Drives
import "units.js" as Units

// One drive in Disk Space's popout (Quick Settings has a line of its own, DriveMeter). A
// two-line PopoutRow: the drive's drawing, its name with the model beside it, what is free of how
// much and where it is mounted, the share used at the end of the name's line (bold from `threshold`
// percent on, so it reads without colour) and a meter under the text. A drive that is not mounted
// says so and has no meter.
PopoutRow {
    id: row

    required property var drive
    // The share (percent) from which the figure is bold: Disk Space's warning; never by default.
    property real threshold: 101
    readonly property bool mounted: drive.mounted !== false
    readonly property real percent: (drive.fraction ?? 0) * 100

    text: drive.title ?? Drives.defaultName(drive)
    description: [Drives.room(drive), drive.mount ?? ""].filter(x => x !== "").join("  ·  ")
    detail: drive.model ?? ""
    value: mounted ? Units.percent(percent) + " used" : "Not mounted"
    valueRole: mounted && percent >= threshold ? "title" : "quiet"
    name: text + (detail !== "" ? ", " + detail : "") + (mounted ? ", " + value : ", not mounted")
    pad: Sizes.spaceS

    leading: Component {
        DriveIcon {
            kind: row.drive.kind ?? "ssd"
            litColor: row.mounted ? Colours.text : Colours.textSecondary
        }
    }
    below: MeterBar {
        visible: row.mounted
        width: parent.width
        height: Sizes.meter
        fraction: row.drive.fraction ?? 0
        fillColor: Colours.text
    }
}
