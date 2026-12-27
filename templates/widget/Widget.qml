import QtQuick
import "../../kit/bar"
import "../../kit/qs"
import "../../kit/motion"

// drift · $human in the Drift bar: $what. The bar hands in `look` (its colours, sizes and font)
// and `conf` (Settings → $human, from defaults.js); docs/WIDGETS.md has the whole contract.
// Once it reads data of its own, it takes the built-in widgets' shape (docs/WIDGETS.md, "One shape"):
// this file the wiring, a pill, a data object and a Popout that answers with signals.
DriftReveal {
    id: root

    property var look: ({})
    property var conf: ({})

    // Whether there is something to show: the pill slides in and out with the Drift motion.
    shown: true
    cfg: look.motion ?? ({})

    // Left click opens this under the pill: the full detail of what the pill shows in short, and a
    // line for "nothing right now". Right click opens the settings page by itself (docs/WIDGETS.md,
    // "The contract"); a refresh goes in `popoutActions`, a middle click in `quickAction()`. It is
    // made of the popout blocks (kit/qs, docs/WIDGETS.md "The popout"), its buttons at the bottom.
    readonly property Component popout: Component {
        PopoutColumn {

            PopoutText {
                role: "body"
                width: parent.width
                wrapMode: Text.WordWrap
                text: "$what"
            }
        }
    }

    BarText {
        look: root.look
        text: "$human"
        tone: root.conf.muted ? "quiet" : "normal"
    }
}
