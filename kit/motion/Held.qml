import QtQuick

// A value that stops following while `when` is false: content that leaves with its container
// keeps what it showed until it is gone (STANDARDS → Motion). `kept` = `value` while `when`, the
// last one taken after; until the object is complete it follows `value`, whatever `when` says.
// The change that empties a list often turns `when` off as well, and the value may arrive first:
// `when` going off in the same pass of the event loop goes back to the value before that change.
QtObject {
    id: held

    property var value
    property bool when: true
    property var kept: value

    // The value before the last take, while this pass of the event loop lasts.
    property var before
    property bool fresh: false

    onValueChanged: {
        if (!when)
            return;
        before = kept;
        if (!fresh) {
            fresh = true;
            // Gone by then (its dock went away in this pass): nothing left to settle.
            Qt.callLater(() => {
                if (held)
                    held.fresh = false;
            });
        }
        kept = value;
    }
    onWhenChanged: {
        if (when)
            kept = value;
        else if (fresh)
            kept = before;
    }
    Component.onCompleted: kept = value
}
