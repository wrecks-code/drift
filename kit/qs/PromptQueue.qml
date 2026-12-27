import QtQuick

// The state of a prompt that asks one thing at a time from a service's queue, without any window
// (the Wi-Fi password prompt, the Bluetooth pairing prompt): `wanted` is the oldest ask (null:
// none), and this is the Overlay's owner (OverlayOwner, as SurfaceState: mapped, shown,
// screenName, windowOn, the unmap guard; finish here; the prompt adds close() and its answers,
// and closes by setting `shown` false). The next ask comes up once the last has left; an ask that
// leaves the queue (answered elsewhere, dropped by the service) closes the prompt.
OverlayOwner {
    id: root

    property var wanted: null
    // The monitor it opens on (the focused one, from the bar).
    property var monitorName: () => ""

    // The ask on screen; kept while the prompt leaves, so nothing changes mid-exit.
    property var ask: null

    onWantedChanged: sync()
    // The panel left: its animation calls finish(); if it never does, the guard unmaps.
    onShownChanged: if (!shown && mapped)
        leftPanel()
    onUnmapDue: finish()
    // Its monitor went away: the ask moves to the focused one, nothing waits unseen.
    onScreenGone: screenName = fallbackScreen()

    function sync() {
        const w = wanted;
        if (w && !mapped) {
            ask = w;
            screenName = monitorName();
            mapped = true;
            Qt.callLater(() => {
                if (root.mapped && root.ask === w && root.wanted === w)
                    root.shown = true;
                else if (root.mapped && !root.shown)
                    root.finish();
            });
        } else if (mapped && shown && (!w || w.id !== ask?.id)) {
            shown = false;
        }
    }
    // The Overlay has left: unmap, then the next ask if one waits.
    function finish() {
        stopGuard();
        if (!mapped)
            return;
        mapped = false;
        ask = null;
        Qt.callLater(sync);
    }
}
