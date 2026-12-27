import QtQuick
import Quickshell
import "kit/qs"

// The Drift greeter, run by greetd's `greeter` user under cage: `drift-greeter`
// (session/drift-greeter) starts it as `qs -p /usr/local/share/drift-greeter/shell.qml`. One
// window, which cage shows fullscreen; logging in is Greeter.qml's.
SurfaceShell {
    // Fonts the user installed in their home, copied next to the greeter: the greeter user can't
    // read that home.
    Variants {
        model: (Quickshell.env("DRIFT_GREETER_FONTS") || "").split(":").filter(f => f !== "")
        delegate: FontLoader {
            required property string modelData
            source: "file://" + modelData
        }
    }
    // window-exempt: the greeter's one window, the whole screen cage gives it; no session around it
    FloatingWindow {
        id: window
        title: "Drift greeter"
        color: Colours.surface
        Greeter {
            anchors.fill: parent
        }
    }

    SurfaceIpc {
        target: "greeter"
    }
}
