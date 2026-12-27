import QtQuick

// What surfaces/dock/DockMenu.qml reads of its dock (Dock.qml), for tests/qml/dockmenu/shell.qml.
// `drift test dockmenu` fails on a name here that Dock.qml does not have (stand_in_strays):
// a property renamed in the dock would keep this suite green and break the menu.
QtObject {
    property string menuKey: ""
    property var groups: ({})
    property real iconBottom: 560
    property real maxIcon: 48
    property real menuCenter: 300
    property real winHeight: 600
    function togglePin(key) {}
}
