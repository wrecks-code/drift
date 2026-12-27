import QtQuick
import qs.kit.qs

// The file named in the settings, for the widget and its settings page. LiveFile reads it once and
// again after every change, without looking at it in between.
LiveFile {
    property string name: ""
    readonly property string folder: decodeURIComponent(String(Qt.resolvedUrl("."))).replace("file://", "")

    path: name.startsWith("~/") ? Paths.home + name.slice(1) : name === "" || name.startsWith("/") ? name : folder + name
}
