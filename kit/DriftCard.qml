import QtQuick
import "qs"
import "motion"

// A titled group of settings rows: heading and description, the rows joined in one card.
// `collapsible` + `expanded` fold it (kit/motion Fold: the body slides open and shut).
// `links` (DriftPage sets it on the "Related" card): the card is that line of links instead.
Column {
    id: card

    property string title: ""
    property string description: ""
    property bool collapsible: false
    property bool expanded: true
    property var links: null
    default property alias content: group.content
    readonly property alias group: group
    // Rows that paint themselves (DriftReorderRow in a drag list) take this to match the card.
    readonly property color rowColor: Ui.rowColor

    width: parent?.width ?? 0
    bottomPadding: Ui.spaceL

    DriftHeading {
        width: parent.width
        visible: card.title !== "" && !card.links
        text: card.title
        collapsible: card.collapsible
        expanded: card.expanded
        onToggleRequested: card.expanded = !card.expanded
    }

    Fold {
        id: body
        width: parent.width
        open: card.expanded || !card.collapsible
        cfg: Ui.motion

        DriftLabel {
            visible: card.description !== ""
            x: Ui.spaceS
            width: Math.min(parent.width - 2 * Ui.spaceS, Ui.textMaxWidth)
            bottomPadding: Ui.spaceM
            text: card.description
            wrapMode: Text.WordWrap
            font.pixelSize: Ui.textS
            color: Ui.surfaceVariantText
        }

        DriftGroup {
            id: group
            width: parent.width
            visible: !card.links
            slotColor: card.rowColor
        }
    }

    DriftRelated {
        visible: !!card.links
        links: card.links ?? []
    }
}
