import QtQuick
import "valuekeys.js" as ValueKeys

// A slider in a popout: the media position and volume, Quick Settings' volume, microphone,
// brightness and app volumes, with one key table and the wheel. `value` from 0 to `maximum`;
// `moved(value)` hands the new one, kept inside. Drag or click to set; Right or Up and Left or
// Down step by `step` (a share of `maximum`), Home and End go to the ends, the wheel steps too.
// `live: false` (nothing to set) dims it and Tab passes it by; `dim` (muted) only dims it.
// It draws with SliderTrack.
Item {
    id: s

    property real value: 0
    property real maximum: 1
    property real step: 0.05
    property bool live: true
    property bool dim: false
    property string accessibleName: ""

    signal moved(real value)

    readonly property real f: maximum > 0 ? Math.max(0, Math.min(1, value / maximum)) : 0

    // The value the keys go to, or NaN for a key it does not take.
    function target(key) {
        return ValueKeys.slider(key, value, 0, maximum, step * maximum, true);
    }
    function set(to) {
        s.moved(Math.max(0, Math.min(maximum, to)));
    }

    implicitHeight: Sizes.iconL
    activeFocusOnTab: live && enabled
    Accessible.role: Accessible.Slider
    Accessible.name: accessibleName
    Keys.onPressed: event => {
        const to = target(event.key);
        if (!isNaN(to) && live) {
            set(to);
            event.accepted = true;
        }
    }

    SliderTrack {
        width: parent.width
        anchors.verticalCenter: parent.verticalCenter
        value: s.f
        dim: s.dim || !s.live
        pressed: area.pressed
        focused: s.activeFocus
    }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: s.live
        cursorShape: Qt.PointingHandCursor
        onPressed: mouse => s.set(Math.max(0, Math.min(1, mouse.x / width)) * s.maximum)
        onPositionChanged: mouse => {
            if (pressed)
                s.set(Math.max(0, Math.min(1, mouse.x / width)) * s.maximum);
        }
        onWheel: wheel => {
            const by = s.step * s.maximum;
            s.set(s.value + (wheel.angleDelta.y > 0 ? by : wheel.angleDelta.y < 0 ? -by : 0));
        }
    }
}
