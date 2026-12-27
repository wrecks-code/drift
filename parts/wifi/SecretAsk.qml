import QtQuick
import "../../kit/qs"
import "../../kit/services/network.js" as N

// The Wi-Fi password prompt's state without any window (tests load it as it is): which ask of
// the Network service (`service`: its secretAsk, answerSecret, cancelSecret) is on screen, and
// the Overlay's owner contract (PromptQueue: mapped, shown, screenName, finish; close here). One
// ask at a time; an ask NetworkManager drops closes the prompt.
PromptQueue {
    id: root

    required property var service

    readonly property var fields: N.secretFields(ask)
    readonly property string title: N.secretTitle(ask)
    readonly property string line: N.secretLine(ask)
    // The card's quiet line, and what it says under the fields when the answer was wrong.
    readonly property string intro: N.secretLine(ask ? Object.assign({}, ask, { retry: false }) : ask)
    readonly property string wrong: !ask?.retry ? "" : line !== intro ? line : "That didn't work. Check what you entered and try again."

    wanted: service ? service.secretAsk : null

    function valid(values) {
        return N.secretValid(ask, values);
    }
    // The values the prompt's fields hold ({ key: text }); false when they can't go yet.
    function submit(values) {
        if (!ask || !shown || !valid(values))
            return false;
        service.answerSecret(ask.id, values);
        shown = false;
        return true;
    }
    // Escape, Cancel, a click outside: NetworkManager hears the user canceled.
    function close() {
        if (ask && shown && service.secretAsks.some(a => a.id === ask.id))
            service.cancelSecret(ask.id);
        shown = false;
    }
}
