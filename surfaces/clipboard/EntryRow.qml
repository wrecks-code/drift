import QtQuick
import Quickshell
import "kit/qs"
import "clip.js" as C

// One history entry in the list (a ListRow): what it is at a glance (the picture, the copied file's
// picture, a colour swatch or a kind icon), a title line and what it is.
ListRow {
    id: row

    required property var entry
    required selected
    required property var history
    readonly property string home: Paths.home

    signal picked
    signal pinTapped
    // The pointer over the row, in window coordinates: the panel picks it once the pointer moved.
    signal pointerAt(point p)

    text: C.title(entry)
    description: C.subtitle(entry, home)
    zoom: Config.scale
    leadingSize: Sizes.appIconL // a picture's box, as large as the launcher's app icons
    onClicked: row.picked()
    onPointerMoved: p => row.pointerAt(p)

    Component.onCompleted: history.want(entry)

    // Pinned entries show the pin at rest; the others under the pointer or picked.
    trailing: [
        IconButton {
            size: "s"
            iconName: "push_pin"
            text: row.entry.pinned ? "Unpin" : "Pin"
            on: !!row.entry.pinned
            visible: !!row.entry.pinned || row.hovered || row.selected
            activeFocusOnTab: false
            onClicked: row.pinTapped()
        }
    ]

    // The picture, the swatch or the icon, in a rounded box.
    leading: [
        Rectangle {
            id: box
            anchors.fill: parent
            radius: Sizes.radiusS
            color: row.entry.kind === "colour" ? row.entry.colour : Colours.card
            border.width: row.entry.kind === "colour" ? 1 : 0
            border.color: Colours.outlineVariant
        },
        // Plain clipping: a rounded ClippingRectangle drew nothing in the offscreen render.
        Item {
            clip: true
            anchors.fill: parent
            visible: row.entry.kind === "image" || row.entry.kind === "file"

            Image {
                anchors.fill: parent
                visible: row.entry.kind === "image"
                source: row.entry.kind === "image" && row.history.files[row.entry.id] ? "file://" + row.history.files[row.entry.id] : ""
                sourceSize.width: Math.round(88 * Config.scale)
                sourceSize.height: Math.round(88 * Config.scale)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
            }
            FileThumb {
                anchors.fill: parent
                visible: row.entry.kind === "file"
                path: row.entry.kind === "file" ? row.entry.paths[0] : ""
                history: row.history
            }
        },
        MaterialIcon {
            anchors.centerIn: parent
            visible: row.entry.kind === "text" || row.entry.kind === "link" || row.entry.kind === "binary"
            name: row.entry.kind === "link" ? "link" : row.entry.kind === "binary" ? "draft" : "notes"
            size: Math.round(Sizes.iconL * Config.scale)
            color: Colours.textSecondary
        }
    ]
}