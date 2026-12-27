import QtQuick

// One row in a popout's list: hover and keyboard focus fill it, a click, Enter or Space
// emit `clicked`. `name` is what a screen reader says; `selected` marks the row that is on (the
// running meeting, the network in use: filled, ringed, its title in DemiBold). `clickable: false`
// makes a plain row (no hover, no focus) whose `trailing` button still works.
//
// The two-line row: `text`, a quiet `description` under it, in front an `iconName` or a `leading`
// component (`leadingSize` square, Sizes.iconL), at the end a `trailing` component (a button, a tick, a
// figure), and `below` under the text (a meter). A tap on the trailing item is the item's, not the
// row's. On the title's own line, on its baseline: `detail` quiet beside the title (it elides first)
// and `value` at the right end (`valueRole`). `minHeight` keeps a list of them at one height. Without a title, what the row shows goes inside, as before; the row is as tall as its
// content plus `pad` above and below.
Rectangle {
    id: row

    property string name: text
    property bool selected: false
    property bool clickable: enabled
    property real pad: Sizes.spaceXS
    property string text: ""
    property string description: ""
    property string detail: ""
    property string value: ""
    property string valueRole: "quiet"
    property int textLines: 1
    property int descriptionLines: 1
    property string iconName: ""
    property Component leading: null
    property Component trailing: null
    property real leadingSize: Sizes.iconL
    property alias below: belowInner.data
    // The two-line row's least height (a Quick Settings page's rows line up at one height).
    property real minHeight: 0
    default property alias content: inner.data
    readonly property alias inner: inner
    readonly property alias textItem: titleText
    // Where the title starts in the row: past the icon, for what opens under it.
    readonly property real textX: inner.x + lines.x
    readonly property bool lined: text !== ""
    signal clicked

    width: parent ? parent.width : 0
    // The two-line row's height is known at once (a Column lays it out right away, window or not).
    implicitHeight: (lined ? line.height : inner.childrenRect.height) + 2 * pad
    radius: Sizes.radiusS
    color: selected ? Colours.selected : Colours.fill(false, tap.pressed, row.clickable && hover.hovered)
    border.width: selected ? Sizes.ringWidth : 0
    border.color: Colours.ring

    activeFocusOnTab: clickable
    Accessible.role: Accessible.Button
    Accessible.name: name
    Accessible.description: description
    Keys.onPressed: event => {
        if (row.clickable && Press.activates(event)) {
            row.clicked();
            event.accepted = true;
        }
    }

    Item {
        id: inner
        x: Sizes.spaceSM
        y: row.pad
        width: row.width - 2 * Sizes.spaceSM
        height: childrenRect.height

        // The two-line row: as tall as its text, at least `minHeight`.
        Item {
            id: line
            visible: row.lined
            width: parent.width
            // From the row's own properties, not `visible` (false until the row has a parent).
            height: row.lined ? Math.max(lines.implicitHeight, lead.height, trail.height, row.minHeight - 2 * row.pad) : 0

            Item {
                id: lead
                readonly property bool shown: row.iconName !== "" || row.leading !== null
                visible: shown
                width: shown ? row.leadingSize : 0
                height: width
                anchors.verticalCenter: parent.verticalCenter

                MaterialIcon {
                    anchors.centerIn: parent
                    visible: row.leading === null
                    name: row.iconName
                    size: row.leadingSize
                }
                Loader {
                    anchors.fill: parent
                    sourceComponent: row.leading
                }
            }

            Column {
                id: lines
                x: lead.shown ? lead.width + Sizes.spaceM : 0
                width: (trail.width > 0 ? trail.x - Sizes.spaceS : parent.width) - x
                anchors.verticalCenter: parent.verticalCenter
                spacing: Sizes.spaceXXS

                Item {
                    id: head
                    // What the title and its detail share: the line without the value.
                    readonly property real room: width - (valueText.visible ? valueText.implicitWidth + Sizes.spaceS : 0)
                    width: parent.width
                    height: titleText.height

                    PopoutText {
                        id: titleText
                        width: row.detail === "" && row.value === "" ? head.width : Math.min(implicitWidth, head.room)
                        text: row.text
                        wrapMode: row.textLines > 1 ? Text.Wrap : Text.NoWrap
                        maximumLineCount: row.textLines
                        elide: Text.ElideRight
                        // The row in use reads bold, not only filled.
                        font.weight: row.selected ? Font.DemiBold : Font.Normal
                    }
                    PopoutText {
                        role: "quiet"
                        visible: row.detail !== "" && width > 0
                        x: titleText.width + Sizes.spaceS
                        anchors.baseline: titleText.baseline
                        width: Math.max(0, head.room - x)
                        text: row.detail
                        elide: Text.ElideRight
                    }
                    PopoutText {
                        id: valueText
                        role: row.valueRole
                        visible: row.value !== ""
                        anchors.right: parent.right
                        anchors.baseline: titleText.baseline
                        text: row.value
                        font.features: { "tnum": 1 }
                    }
                }
                PopoutText {
                    role: "quiet"
                    visible: text !== ""
                    width: parent.width
                    text: row.description
                    wrapMode: row.descriptionLines > 1 ? Text.Wrap : Text.NoWrap
                    maximumLineCount: row.descriptionLines
                    elide: Text.ElideRight
                }
                Item {
                    visible: belowInner.children.length > 0
                    width: parent.width
                    height: belowInner.childrenRect.height + Sizes.spaceXS

                    Item {
                        id: belowInner
                        y: Sizes.spaceXS
                        width: parent.width
                    }
                }
            }

            Loader {
                id: trail
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: row.trailing
                // No size of its own: the Loader takes the item's (its implicit size, or the size the
                // item sets itself, as PillButton does). Sized from the item, it resized the item and
                // read that back: a binding loop on height.
            }
        }
    }

    HoverHandler {
        id: hover
        enabled: row.clickable
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        id: tap
        enabled: row.clickable
        onTapped: point => {
            const p = trail.mapFromItem(row, point.position.x, point.position.y);
            if (!(trail.item && trail.contains(p)))
                row.clicked();
        }
    }

    FocusRing {
        parent: row
        inside: true
        radius: row.radius
    }
}
