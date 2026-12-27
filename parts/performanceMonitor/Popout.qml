import QtQuick
import "../../kit/qs"

// drift · Performance Monitor's popout: tabs for CPU / GPU / RAM (the power profiles' Segments,
// kit/qs) and the top apps of the tab, read while it is open.
PopoutColumn {
    id: popout

    property var look: ({})
    property Load load: null
    property bool active: false

    Segments {
        width: parent.width
        tabs: true
        model: popout.load?.tabs ?? []
        labelFor: k => k.toUpperCase()
        current: popout.load?.tab ?? ""
        onPicked: key => popout.load.tab = key
    }

    TopApps {
        width: parent.width
        look: popout.look
        load: popout.load
        active: popout.active
    }
}
