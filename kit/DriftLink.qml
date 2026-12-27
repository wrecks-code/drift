import QtQuick
import "qs"

// A link that opens another Drift page, in a page's "Related" card (drawn there by DriftRelated): `to` = its id (driftStyle). Its name and icon are the
// target part's (part.json `name`, `icon`), its line the part's `hint` (else its `what`); a page
// sets `description` only when the link means something narrower there.
DriftRow {
    id: link
    required property string to
    // false: it does not matter in the page's current state.
    property bool applies: true
    readonly property var target: Parts.list.find(p => p.store === to) ?? null

    width: parent?.width ?? 0
    text: target?.name ?? ""
    description: target?.hint ?? target?.what ?? ""
    iconName: target?.icon ?? ""
    clickable: true
    showChevron: true
    onClicked: DriftNav.open(to)
}
