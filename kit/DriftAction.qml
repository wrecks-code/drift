import QtQuick
import "launch"

// A row that runs something: opens a ready tool (Volume Control, Blueman), skips to the next
// picture. `command` = argv; `iconName`, `text`, `description` as on DriftLink.
DriftRow {
    property var command: []
    width: parent?.width ?? 0
    clickable: true
    showChevron: true
    // Launch.app: its own scope, so what it opens stays when the settings window closes.
    onClicked: Launch.app(command)
}
