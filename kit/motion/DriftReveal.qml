import QtQuick
import QtQuick.Effects

// Bar widgets that come and go (network traffic, privacy, bell, update news, …): wraps the
// pill content, grows/shrinks its width so the neighbours slide, and plays the Drift motion
// on the content. Hosts call setVisibilityOverride(true) on `coming` and (false) on `gone`, so
// the host only collapses the pill's own padding once the content has left.
//   cfg: DriftSettings.store("driftStyle")  (passed in: this folder imports no qs.* module)
Item {
    id: r

    property bool shown: true
    // Stays in although `shown` says leave, until it is let go (the bar: while a popout hangs under
    // the pill). It keeps what is there and brings nothing in.
    property bool held: false
    readonly property bool stays: shown || (held && present)
    property var cfg: ({})
    // +1 = drops in from above (top bar), -1 = rises from below.
    property real from: 1
    // Bar widgets leave on their own (after a hold), so their exit is calmer than the launcher's.
    property real leaveScale: 2.5
    default property alias content: holder.data

    signal coming
    signal gone

    readonly property Item item: holder.children.length > 0 ? holder.children[0] : null
    readonly property real natW: item ? item.implicitWidth : 0
    readonly property real natH: item ? item.implicitHeight : 0
    readonly property bool present: ap.present
    // On its way in or out, also while it stands still for want of frames.
    readonly property bool playing: ap.running

    // Overshoot stays inside the content (scale), the width never jiggles the neighbours. With
    // "Reduce motion" the width is there at once and the content fades (ap.room).
    implicitWidth: Math.round(Math.max(0, Math.min(1, ap.room)) * natW)
    implicitHeight: natH

    property bool go: false
    Component.onCompleted: go = shown
    onStaysChanged: {
        if (stays) {
            coming();
            go = true;
        } else {
            go = false;
        }
    }

    Appear {
        id: ap
        shown: r.go
        cfg: r.cfg
        leaveScale: r.leaveScale
        unit: 0.3
        onPresentChanged: if (!present) r.gone()
    }

    Item {
        id: clipper
        y: -8
        width: r.implicitWidth
        height: r.natH + 16
        clip: ap.running

        Item {
            id: holder
            x: (clipper.width - r.natW) / 2
            y: 8 - ap.lift * r.from
            width: r.natW
            height: r.natH
            opacity: ap.o
            scale: ap.s
            layer.enabled: ap.blur > 0.001
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: ap.blur
                blurMax: 16
            }
        }
    }
}
