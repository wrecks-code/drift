import QtQuick
import "bar/widget.js" as W

// The base option of a bar widget (docs/WIDGETS.md, `display`), as the first card of its page: the
// settings app puts it above the page of a part with `"display": true` in part.json, so a widget's
// own Settings.qml never repeats it. Its values live in the widget's store like the rest.
DriftPage {
    id: page

    // `store`: the widget's store id (part.json `store`), handed in by the settings app.
    // The part's own defaults.js; a part may start in another mode than the base one.
    property var partDefaults: ({})

    defaults: W.withBase(partDefaults)

    DriftCard {
        title: "Behaviour"
        description: "Compact keeps the widget short; the details are in its popout"
        DriftSegments {
            page: page
            key: "display"
            text: "Show"
            options: W.modes
        }
    }
}
