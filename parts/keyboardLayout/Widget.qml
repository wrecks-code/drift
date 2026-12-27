import QtQuick
import "../../kit/bar"
import "../../kit/motion"

// drift · Keyboard Layout in the Drift bar: the active layout ("de", "us", Layouts), only while more
// than one is set. A click switches to the next one, like the switch key.
DriftReveal {
    id: root

    property var look: ({})
    property var conf: ({})

    readonly property Layouts layouts: Layouts {}

    shown: layouts.code !== ""
    cfg: look.motion ?? ({})

    function activate() {
        layouts.next();
    }

    BarText {
        look: root.look
        text: root.layouts.code
    }
}
