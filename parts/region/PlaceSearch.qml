import QtQuick
import Quickshell
import "../../kit/qs/agent.js" as Agent
import "places.js" as Places

// Looks up what was typed once the typing rests: `query` in, `matches` and `message` out.
QtObject {
    id: root

    property string query: ""
    property var matches: []
    // Why there are none ("" while there are some, or nothing was asked).
    property string message: ""
    readonly property bool offline: Quickshell.env("DRIFT_OFFLINE") === "1"
    property int asked: 0

    onQueryChanged: {
        asked++;
        matches = [];
        message = "";
        if (Places.url(query) !== "")
            rest.restart();
        else
            rest.stop();
    }

    // What the service said to request `n`; an answer to an older one is dropped.
    function answered(n, text) {
        if (n !== asked)
            return;
        late.stop();
        try {
            matches = Places.parse(text);
            message = matches.length === 0 ? "No place of that name" : "";
        } catch (e) {
            message = "The place search did not answer. Are you online?";
        }
    }
    function ask() {
        const n = asked;
        if (offline)
            return answered(n, "");
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState === XMLHttpRequest.DONE)
                root.answered(n, xhr.responseText);
        };
        Agent.get(xhr, Places.url(query));
        xhr.send();
        late.restart();
    }

    readonly property Timer rest: Timer {
        interval: 400
        onTriggered: root.ask()
    }
    readonly property Timer late: Timer {
        interval: 10000
        onTriggered: root.answered(root.asked, "")
    }
}
