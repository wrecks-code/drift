import QtQuick
import "../../kit/bar"
import "../../kit/bar/drives.js" as Drives
import "../../kit/bar/units.js" as Units
import "../../kit/qs"

// One drive in Quick Settings, on one line: its drawing, its name, a meter in the free width
// and the share used at the end, bold from `threshold` percent on, so it reads without colour; a
// drive that is not mounted says so in place of both. Resting on it shows the rest in a tooltip:
// model, what is free of how much, where it is mounted. Disk Space's popout has it all (DriveRow).
Item {
    id: row

    required property var drive
    property real threshold: 101
    // The name's column, the same in every row (DriveLine), so the meters line up.
    property real nameWidth: nameImplicit
    readonly property real nameImplicit: Math.ceil(nameText.implicitWidth)
    readonly property bool mounted: drive.mounted !== false
    readonly property real percent: (drive.fraction ?? 0) * 100
    readonly property bool full: mounted && percent >= threshold
    readonly property string value: mounted ? Units.percent(percent) : "Not mounted"
    readonly property string details: [drive.model ?? "", Drives.room(drive), drive.mount ?? ""].filter(x => x !== "").join("\n")

    implicitHeight: nameText.implicitHeight + 2 * Sizes.spaceXS
    Accessible.role: Accessible.StaticText
    Accessible.name: nameText.text + ", " + (mounted ? value + " used" : "not mounted")
    Accessible.description: details

    DriveIcon {
        id: icon
        x: Sizes.spaceSM
        width: Sizes.iconM
        height: width
        anchors.verticalCenter: parent.verticalCenter
        kind: row.drive.kind ?? "ssd"
        litColor: row.mounted ? Colours.text : Colours.textSecondary
    }
    PopoutText {
        id: nameText
        // As a tile's title: smaller than a list's main line, the weight for "off".
        role: "title"
        font.weight: Font.Medium
        anchors.left: icon.right
        anchors.leftMargin: Sizes.spaceM
        anchors.verticalCenter: parent.verticalCenter
        width: row.nameWidth
        text: row.drive.title ?? Drives.defaultName(row.drive)
        elide: Text.ElideRight
    }
    MeterBar {
        visible: row.mounted
        anchors.left: nameText.right
        anchors.leftMargin: Sizes.spaceM
        anchors.right: valueText.left
        anchors.rightMargin: Sizes.spaceS
        anchors.verticalCenter: parent.verticalCenter
        height: Sizes.meter
        fraction: row.drive.fraction ?? 0
        fillColor: Colours.text
    }
    PopoutText {
        id: valueText
        role: row.full ? "title" : "quiet"
        anchors.right: parent.right
        anchors.rightMargin: Sizes.spaceSM
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(implicitWidth, widest.width)
        horizontalAlignment: Text.AlignRight
        text: row.value
        font.features: { "tnum": 1 }
    }
    // The figure's column is as wide as its widest figure: the meters end at one line too.
    TextMetrics {
        id: widest
        font.family: valueText.font.family
        font.pixelSize: valueText.font.pixelSize
        font.weight: Font.DemiBold
        text: Units.percent(100)
    }

    HoverHandler {
        id: hover
    }
    TipWindow {
        owner: row
        shown: hover.hovered
        text: row.details
    }
}
