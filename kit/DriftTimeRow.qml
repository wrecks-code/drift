import QtQuick
import "qs/fields.js" as Fields

// A time of day, "HH:MM" on the 24-hour clock: typed and checked, or stepped with the
// keys Night Light's handles use (Up / Down 15 minutes, Page Up / Down an hour, fields.js
// `timeStep`).
DriftText {
    id: row
    check: t => Fields.timeOfDay(t)
    description: "24-hour time"
    onKeyPressed: event => {
        const step = event.key === Qt.Key_Left || event.key === Qt.Key_Right ? 0 : Fields.timeStep(event.key);
        if (step === 0)
            return;
        row.error = "";
        row.page.set(row.key, Fields.stepTime(row.page.v(row.key), step));
        event.accepted = true;
    }
}
