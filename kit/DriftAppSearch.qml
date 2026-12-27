import QtQuick
import Quickshell
import "qs"

// Pick an installed app: a search field and, under it, the first six apps whose name has
// the words, each a row with its icon and its desktop id. `picked(entry)` hands over the
// DesktopEntry; the row of `current` (a desktop id) shows a check. `text`/`description` title the
// field's row. `browse`: every app is there before anything is typed, in a list that scrolls,
// without the ids in `without`. Enter picks the first match of what was typed.
Column {
    id: root

    property string text: ""
    property string description: ""
    property string current: ""
    property bool browse: false
    property var without: []
    // What the field holds (tests type here).
    property alias searchText: field.text
    readonly property string query: field.text.trim().toLowerCase()
    readonly property var matches: {
        if (query === "" && !browse)
            return [];
        const found = DesktopEntries.applications.values.filter(a => !a.noDisplay && !without.includes(a.id) && a.name.toLowerCase().includes(query)).sort((a, b) => a.name.localeCompare(b.name));
        return browse ? found : found.slice(0, 6);
    }
    readonly property real rowHeight: browse ? Ui.rowMinHeight : Ui.rowMinHeightTwoLine
    signal picked(var entry)

    function clear() {
        searchText = "";
    }
    function focusField() {
        field.input.forceActiveFocus();
    }

    width: parent?.width ?? 0

    DriftRow {
        width: parent.width
        paddingH: root.browse ? 0 : Ui.rowPaddingH
        text: root.text
        description: root.description
        below: DriftField {
            id: field
            width: parent.width
            iconName: "search"
            placeholderText: "Search installed apps"
            onAccepted: if (root.query !== "" && root.matches.length > 0)
                root.picked(root.matches[0])
        }
    }
    DriftEmpty {
        visible: root.browse && root.query !== "" && root.matches.length === 0
        iconName: "search_off"
        text: "No app of that name"
    }
    Item {
        width: parent.width
        height: list.height
        visible: root.matches.length > 0

        ListView {
            id: list
            objectName: "appList"
            width: parent.width - (bar.visible ? bar.width + Ui.spaceXS : 0)
            height: Math.min(root.matches.length, 6) * root.rowHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.matches

            delegate: DriftRow {
                id: app
                required property var modelData
                width: list.width
                height: root.rowHeight
                text: modelData.name
                description: root.browse ? "" : modelData.id
                clickable: true
                onClicked: root.picked(modelData)
                leading: AppIcon {
                    size: Ui.iconL
                    source: IconFiles.entrySource(app.modelData.icon)
                    name: app.modelData.name
                }

                DriftIcon {
                    visible: root.current !== "" && root.current === app.modelData.id
                    anchors.verticalCenter: parent.verticalCenter
                    name: "check"
                    size: Ui.iconL
                    color: Ui.primary
                }
            }
        }
        DriftScrollBar {
            id: bar
            flickable: list
            anchors.right: parent.right
            height: parent.height
        }
    }
}
