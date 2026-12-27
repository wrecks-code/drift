import QtQuick
import qs.kit.bar
import qs.kit.qs

// The pill: what the bar shows. `look` (the bar's colours, sizes, font) and `conf` (this
// widget's settings, typed by widget.json's defaults) are handed in by the bar. Text and icons in
// the pill are BarText and BarIcon with a `tone` (docs/WIDGETS.md, "Text and icons in the pill").
Row {
    id: widget

    property var look: ({})
    property var conf: ({})

    spacing: look.spaceXS ?? 4

    // Left click opens this under the pill: every widget has one (docs/WIDGETS.md, "The contract").
    // Right click opens this widget's settings page by itself. A popout is made of the popout
    // blocks (docs/WIDGETS.md, "The popout"): PopoutText, PopoutRow, PopoutDivider, PopoutFooter.
    readonly property Component popout: Component {
        PopoutColumn {
            PopoutText {
                role: "body"
                width: parent.width
                wrapMode: Text.WordWrap
                text: "More about " + (widget.conf.label ?? "Example")
            }
        }
    }

    BarIcon {
        anchors.verticalCenter: parent.verticalCenter
        look: widget.look
        name: "event"
        visible: widget.conf.showIcon === true
    }

    BarText {
        anchors.verticalCenter: parent.verticalCenter
        look: widget.look
        text: widget.conf.label ?? "Example"
    }
}
