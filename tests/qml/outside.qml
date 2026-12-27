import QtQuick
import "../kit/qs"

// Loaded by tests/qml/settings.qml from outside its config folder: the
// DriftSettings singleton only resolves there through kit/qs/qmldir.
QtObject {
    readonly property var stored: DriftSettings.store("driftTest")
}
