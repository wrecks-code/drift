import QtQuick
import "../kit"
import "../kit/qs"

// The panel a bar popout draws in, without its window (tests load it as it is): the shared
// Drift panel, a heading row (the title, the widget's `popoutActions` as icon buttons on its
// right: refresh and the like, each with its `text` as a tooltip while the pointer rests on it),
// and the popout's content sized to the card. `spec` is the strip's
// popout ({ title, width, content, actions, … }); the content reads it as `parent.spec`.
// The card is at most `maxHeight` tall (the screen below the bar, PopoutLayer); a taller content
// scrolls under the heading, with the shared scrollbar. A popout has no height limit of its own.
// A `bare` popout has no panel, heading or inset: its content is its own shape and brings itself in
// and out (`parent.shown`, from `parent.originX`, the centre of the pill that opened it).
Item {
    id: card

    property var spec: null
    property real maxHeight: Infinity
    // What the card holds (heading and content), faded while the layer swaps one popout for another
    //; the panel under it stays.
    property real contentOpacity: 1
    readonly property bool bare: spec?.bare === true
    property bool shown: true
    property real originX: width / 2
    // Bare: room around the content for its movement (PopoutLayer places the card without it).
    readonly property int bleed: bare ? Sizes.spaceXL : 0
    readonly property int pad: bare ? bleed : Sizes.popoutPad
    readonly property var actions: spec?.actions ?? []
    readonly property bool heading: title.text !== "" || actions.length > 0
    readonly property alias actionRow: actionRow
    // The popout's content (`content.item`) and what scrolls it.
    readonly property alias content: body
    readonly property alias scroller: scroll

    width: (spec?.width ?? Sizes.popoutNarrow) + 2 * bleed
    implicitHeight: scroll.y + scroll.height + pad

    Rectangle {
        visible: !card.bare
        anchors.fill: parent
        radius: Sizes.radiusL
        color: DriftSettings.panel
    }

    // Clicks inside stay inside (the window behind closes the popout on a click).
    MouseArea {
        anchors.fill: parent
        enabled: !card.bare
    }

    PopoutText {
        id: title
        role: "heading"
        visible: card.heading
        opacity: card.contentOpacity
        x: card.pad
        y: card.pad
        width: card.width - 2 * card.pad - (actionRow.width > 0 ? actionRow.width + Sizes.spaceS : 0)
        text: card.spec?.title ?? ""
        elide: Text.ElideRight
    }

    // The widget's actions, right of the title: an icon each, its `text` for screen readers and as
    // a tooltip under it (above the content). Tab reaches them, Enter or Space run them.
    Row {
        id: actionRow
        z: 1
        opacity: card.contentOpacity
        anchors.right: parent.right
        anchors.rightMargin: card.pad - Sizes.spaceSM
        y: card.pad + Math.round((title.height - Sizes.buttonS) / 2)
        spacing: Sizes.spaceXXS

        // model-exempt: the header's buttons come from the widget's spec, fixed while the popout is open
        Repeater {
            model: card.actions

            delegate: IconButton {
                id: action
                required property var modelData
                size: "s"
                iconName: modelData.icon ?? ""
                text: modelData.text ?? ""
                // Under the icon, its right edge on the icon's: it stays inside the card.
                tipAlign: Qt.AlignRight
                onClicked: action.modelData.run?.()
            }
        }
    }

    // The content and, while it is taller than the room, the shared scrollbar in a strip beside it.
    // A Flickable (its column laid out without a window: tests load the card without one).
    Item {
        id: scroll
        opacity: card.contentOpacity
        readonly property real maxHeight: Math.max(0, card.maxHeight - y - card.pad)
        readonly property alias flickable: flick
        x: card.pad
        y: card.pad + (title.visible ? title.height + Sizes.spaceM : 0)
        width: card.width - 2 * card.pad
        height: flick.height

        Flickable {
            id: flick
            width: parent.width - (bar.visible ? bar.width + Sizes.spaceXS : 0)
            height: Math.min(body.height, scroll.maxHeight)
            contentWidth: width
            contentHeight: body.height
            interactive: contentHeight > height
            // Cut only while it scrolls: a tooltip or shadow at the content's edge stays whole.
            clip: interactive
            boundsBehavior: Flickable.StopAtBounds

            Loader {
                id: body
                readonly property var spec: card.spec
                readonly property bool shown: card.shown
                readonly property real originX: card.originX - card.pad
                width: flick.width
                sourceComponent: card.spec?.content ?? null
            }
        }

        DriftScrollBar {
            id: bar
            flickable: flick
            slim: true
            anchors.right: parent.right
            height: flick.height
        }
    }
}
