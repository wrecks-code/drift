pragma Singleton
import QtQuick

// The keys that press a focused button, row or tile: Space, Return and Enter.
//   Keys.onPressed: event => { if (Press.activates(event)) { go(); event.accepted = true; } }
QtObject {
    function activates(event) {
        return event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
    }
}
