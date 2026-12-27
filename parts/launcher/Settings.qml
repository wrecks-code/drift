import QtQuick
import "../../kit"
import "defaults.js" as D
import "../../kit/qs/fields.js" as Fields
import "../../kit/qs"

// Defaults live in defaults.js, which ~/.config/quickshell/launcher/ links and reads too.
DriftPage {
    id: page
    store: "driftLauncher"
    defaults: D.defaults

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
        DriftText { page: page; key: "webEngineUrl"; visible: page.v("webEngine") === "custom"; text: "Address"; description: "%s marks where the search goes"; check: t => Fields.contains(t, ["%s"]) }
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
