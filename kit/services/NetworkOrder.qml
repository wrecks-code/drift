import QtQuick

// The Wi-Fi networks in the order the lists show them: connected first, then saved ones,
// then by signal. `list` is a new array only when that order or the set of networks changes, never
// for a signal change that moves nothing: a Repeater on it rebuilds every row on a new array, and
// a join form typed into inside a row would lose its text and focus. While `holds` > 0 (a page has
// a join form open) the list stays as it is: a network that went away leaves (its row would be
// empty), a new one waits until the form closes.
QtObject {
    id: order

    property var networks: []
    property int holds: 0
    property var list: []

    readonly property var fresh: networks.slice().sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (b.signalStrength - a.signalStrength))

    function same(a, b) {
        return a.length === b.length && a.every((n, i) => n === b[i]);
    }
    function update() {
        let next = fresh;
        if (holds > 0 && list.length > 0)
            next = list.filter(n => next.includes(n));
        if (!same(next, list))
            list = next;
    }

    onFreshChanged: update()
    onHoldsChanged: update()
    Component.onCompleted: update()
}
