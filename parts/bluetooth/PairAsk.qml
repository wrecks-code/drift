import QtQuick
import "../../kit/qs"
import "pairing.js" as P

// The Bluetooth pairing prompt's state without any window (tests load it as it is): which ask of
// the Bluetooth service (`service`: its pairAsks, pairAsk, answerPair, cancelPair) is on screen,
// and the Overlay's owner contract (PromptQueue: mapped, shown, screenName, finish; close here).
// One ask at a time; an ask BlueZ drops (Cancel, paired, timeout) closes the prompt.
PromptQueue {
    id: root

    required property var service

    // Keys typed on the device so far (show-passkey), as BlueZ reports them.
    readonly property int entered: {
        const live = service ? service.pairAsks.find(a => a.id === ask?.id) : null;
        return live?.entered ?? ask?.entered ?? 0;
    }
    readonly property string title: P.title(ask)
    readonly property string line: P.line(ask)
    readonly property string code: P.codeText(ask?.code)
    readonly property var field: P.field(ask)
    readonly property string yesLabel: P.yesLabel(ask)
    readonly property string noLabel: P.noLabel(ask)

    wanted: service ? service.pairAsk : null

    // The last yes ({ device, at }): the same device asking again soon after means it did not pair
    // (BlueZ tells the agent nothing else); the card says so with the kit's wrong answer.
    property var lastYes: null
    property string wrong: ""
    onAskChanged: wrong = P.wrong(ask, lastYes, Date.now())

    function valid(text) {
        return P.valid(ask, text);
    }
    function waiting() {
        return !!ask && shown && service.pairAsks.some(a => a.id === ask.id);
    }
    // Yes (with the PIN or code typed); false when it can't go yet.
    function submit(text) {
        if (!waiting() || !valid(text))
            return false;
        service.answerPair(ask.id, P.answer(ask, text));
        lastYes = { device: ask.device, at: Date.now() };
        shown = false;
        return true;
    }
    // The no button: BlueZ hears "rejected"; for a shown code it stops the pairing.
    function refuse() {
        if (waiting()) {
            if (P.isShow(ask))
                service.cancelPair(ask.id);
            else
                service.answerPair(ask.id, {
                    ok: false
                });
        }
        shown = false;
    }
    // Escape, a click outside: BlueZ hears "canceled".
    function close() {
        if (waiting())
            service.cancelPair(ask.id);
        shown = false;
    }
}
