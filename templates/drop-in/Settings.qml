import QtQuick
import qs.kit

// Its page in Settings → Bar (optional: without this file the widget has no settings).
// The app hands in where the values live and their defaults (widget.json); each row names its key.
DriftPage {
    id: page

    DriftCard {
        title: "Look"
        DriftText { page: page; key: "label"; text: "What it shows" }
        DriftToggle { page: page; key: "showIcon"; text: "Show the icon" }
    }
}
