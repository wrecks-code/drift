import QtQuick
import "../../kit"
import "defaults.js" as D
import "web.js" as Web
import "../../kit/motion"
import "../../kit/qs"

// Defaults live in defaults.js, which ~/.config/quickshell/launcher/ links and reads too.
DriftPage {
    id: page
    store: "driftLauncher"
    defaults: D.defaults

    readonly property var webKeys: v("webKeys")
    property bool adding: false
    // Adds what the three fields hold; they empty and shut.
    function addKey() {
        const e = Web.entry(keyField.text, keyName.text, keyUrl.text, webKeys);
        if (!e)
            return;
        set("webKeys", webKeys.concat([e]));
        adding = false;
        keyField.text = keyName.text = keyUrl.text = "";
    }

    DriftCard {
        title: "Behaviour"
        DriftToggle { page: page; key: "newWorkspace"; text: "Open apps on an empty workspace"; description: "Ctrl+Enter opens it on the current one" }
        DriftToggle { page: page; key: "showDock"; text: "Show the dock while the launcher is open" }
    }

    DriftCard {
        title: "Look"
        DriftSizeRow { page: page; key: "size" }
        DriftAction { command: ["qs", "-c", "launcher", "ipc", "call", "launcher", "open"]; iconName: "visibility"; text: "Show"; description: "Opens the launcher on this monitor; Escape closes it" }
    }

    DriftCard {
        title: "Results"
        description: "What the list shows while you type, besides apps"
        DriftToggle { page: page; key: "windows"; text: "Open windows" }
        DriftToggle { page: page; key: "settingsPages"; text: "Settings pages" }
        DriftToggle { page: page; key: "files"; text: "Files"; description: "From three typed letters on" }
        DriftToggle { page: page; key: "recent"; text: "Recent"; description: "Up and Down in the empty search field step through them" }
        DriftSegments { page: page; key: "webEngine"; text: "Web search"; options: [{ label: "DuckDuckGo", value: "duckduckgo" }, { label: "Google", value: "google" }, { label: "Startpage", value: "startpage" }, { label: "Own address", value: "custom" }] }
        DriftText { page: page; key: "webEngineUrl"; visible: page.v("webEngine") === "custom"; text: "Address"; description: "%s marks where the search goes"; check: t => Web.urlProblem(t) }
    }

    DriftCard {
        title: "Web search keys"
        description: "A key and a space in front of the search pick the site"

        DriftRow {
            text: "Built in"
            description: Web.KEYS.map(e => e.key + " " + e.name).join("  \u00b7  ")
        }
        Repeater {
            model: page.webKeys
            DriftRow {
                id: keyRow
                required property var modelData
                required property int index
                objectName: "webKey-" + index
                text: modelData.key + "  \u00b7  " + modelData.name
                description: modelData.url
                DriftRemoveButton {
                    anchors.verticalCenter: parent.verticalCenter
                    onConfirmed: page.set("webKeys", page.webKeys.filter((_, i) => i !== keyRow.index))
                }
            }
        }
        DriftRow {
            objectName: "addWebKey"
            iconName: page.adding ? "expand_less" : "add"
            text: "Add key"
            clickable: true
            onClicked: page.adding = !page.adding
            below: Fold {
                width: parent.width
                open: page.adding
                cfg: Ui.motion
                onOpenChanged: {
                    if (open)
                        keyField.input.forceActiveFocus();
                }

                Column {
                    width: parent.width
                    spacing: Ui.spaceM

                    DriftField {
                        id: keyField
                        objectName: "webKeyKey"
                        readonly property string problem: Web.keyProblem(text, page.webKeys)
                        width: parent.width
                        label: "Key"
                        error: problem !== ""
                        description: problem !== "" ? problem : "Wins over a built-in one with the same letters"
                        placeholderText: "osm"
                        maximumLength: 20
                        onAccepted: page.addKey()
                    }
                    DriftField {
                        id: keyName
                        objectName: "webKeyName"
                        width: parent.width
                        label: "Name (optional)"
                        placeholderText: "OpenStreetMap"
                        maximumLength: 40
                        onAccepted: page.addKey()
                    }
                    DriftField {
                        id: keyUrl
                        objectName: "webKeyUrl"
                        readonly property string problem: Web.urlProblem(text)
                        width: parent.width
                        label: "Address"
                        error: problem !== ""
                        description: problem !== "" ? problem : "%s marks where the search goes"
                        placeholderText: "https://www.openstreetmap.org/search?query=%s"
                        onAccepted: page.addKey()
                    }
                    PillButton {
                        objectName: "saveWebKey"
                        anchors.right: parent.right
                        text: "Add"
                        on: true
                        enabled: Web.entry(keyField.text, keyName.text, keyUrl.text, page.webKeys) !== null
                        onClicked: page.addKey()
                    }
                }
            }
        }
    }

    DriftCard {
        title: "Most used apps"
        description: "While the search field is empty"
        DriftSegments { page: page; key: "favoritesStyle"; text: "Where"; options: [{ label: "Off", value: "off" }, { label: "Above", value: "above" }, { label: "In the field", value: "inside" }, { label: "Below", value: "below" }] }
        DriftToggle { page: page; key: "favoritesTiles"; visible: page.v("favoritesStyle") !== "off"; text: "Show as tiles" }
        DriftSlider { page: page; key: "favoriteCount"; visible: page.v("favoritesStyle") !== "off"; text: "How many"; description: page.v("favoritesStyle") === "inside" ? "At most 5 fit in the field" : ""; minimum: 3; maximum: 10 }
    }

    DriftCard {
        title: "Calculator and emoji"
        DriftToggle { page: page; key: "calculator"; text: "Calculator"; description: "Type a sum; Enter copies the result" }
        DriftToggle { page: page; key: "emojiSearch"; text: "Emoji and symbols"; description: "Start with : and a name" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftLanding" }
        DriftLink { to: "driftStyle" }
    }
}
