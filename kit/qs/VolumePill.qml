import QtQuick
import "../motion/motion.js" as M
import "../bar/units.js" as Units
import "valuekeys.js" as ValueKeys

// One volume as the OSD shows it: a pill full of water up to the level, the app's or device's
// picture, the name and the value. The whole pill is the slider: drag or click sets it, the
// wheel and the arrow keys step 5%; a click on the picture (or Enter) mutes. Muted reads as a
// crossed-out speaker on the picture, the word and faint water, not as a colour. The body under it
// is the popout's (DropRows); `bodyX` and `bodyWidth` are where that is now, `ink` how far the
// content is in.
Item {
    id: pill

    property string name: ""
    property bool app: false
    property string appIcon: ""
    property string iconName: "volume_up"
    // Instead of an icon: a person's face.
    property Component face: null
    // A small mark on the picture.
    property string badge: app && muted ? "volume_off" : ""
    // 0..maximum (1 = 100%); the full pill is `maximum`. `snap` rounds what a drag gives.
    property real value: 0
    property real maximum: 1
    property var snap: v => v
    property bool muted: false
    // Open but playing nothing: the word and faint water; its volume is for when it plays again.
    property bool silent: false
    readonly property bool faint: muted || silent
    property real bodyX: 0
    property real bodyWidth: width
    property real ink: 1

    signal moved(real value)
    signal muteTapped

    readonly property real pictureZone: picture.x + picture.width + Sizes.spaceS

    // The water: at the pointer while it drags, else on its way to the value.
    property real drag: -1
    property real level: 0
    readonly property real wanted: ink > 0 ? value / maximum : 0
    onWantedChanged: if (drag < 0)
        rise()
    function rise() {
        levelAnim.stop();
        levelAnim.to = wanted;
        levelAnim.start();
    }
    NumberAnimation {
        id: levelAnim
        target: pill
        property: "level"
        duration: M.moveMs(DriftSettings.motion)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: M.sizeCurve(DriftSettings.motion)
    }
    readonly property bool moving: levelAnim.running

    function set(to) {
        pill.moved(Math.max(0, Math.min(maximum, to)));
    }

    implicitHeight: Sizes.iconL + 2 * Sizes.spaceL
    activeFocusOnTab: enabled
    Accessible.role: Accessible.Slider
    Accessible.name: name
    Keys.onPressed: event => {
        const to = ValueKeys.slider(event.key, value, 0, maximum, 0.05 * maximum, false);
        if (!isNaN(to))
            set(to);
        else if (Press.activates(event))
            muteTapped();
        else
            return;
        event.accepted = true;
    }

    TimeFill {
        x: pill.bodyX
        width: pill.bodyWidth
        height: parent.height
        opacity: pill.ink
        level: pill.level
        radius: Sizes.pill(height)
        body: pill.faint ? Colours.hover : Colours.selected
        rim: pill.faint ? Colours.outlineVariant : Colours.text
    }

    Item {
        id: picture
        x: Sizes.spaceL
        width: Sizes.iconXL
        height: Sizes.iconXL
        opacity: pill.ink
        anchors.verticalCenter: parent.verticalCenter

        Loader {
            anchors.centerIn: parent
            sourceComponent: pill.face
            opacity: pill.muted ? Colours.disabledLevel : 1
        }
        AppIcon {
            visible: pill.app
            anchors.centerIn: parent
            size: area.onPicture ? Sizes.iconXL : Sizes.iconL + Sizes.spaceXS
            source: pill.appIcon
            name: pill.name
            opacity: pill.muted ? Colours.disabledLevel : 1

            Behavior on size {
                NumberAnimation {
                    duration: M.moveMs(DriftSettings.motion)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: M.microCurve(DriftSettings.motion)
                }
            }
        }
        MaterialIcon {
            visible: !pill.app && !pill.face
            anchors.centerIn: parent
            name: pill.muted ? "volume_off" : pill.iconName
            size: Sizes.iconL
        }
        Rectangle {
            visible: pill.badge !== ""
            x: parent.width - width + Sizes.spaceXS
            y: parent.height - height + Sizes.spaceXS
            width: Sizes.iconM
            height: width
            radius: Sizes.circle(height)
            color: Colours.surfaceHighest

            MaterialIcon {
                anchors.centerIn: parent
                name: pill.badge
                size: Sizes.iconS
            }
        }
    }

    PopoutText {
        role: "body"
        anchors.left: picture.right
        anchors.leftMargin: Sizes.spaceM
        anchors.right: percent.left
        anchors.rightMargin: Sizes.spaceS
        anchors.verticalCenter: parent.verticalCenter
        opacity: pill.ink
        // The OSD's line.
        font.pixelSize: Sizes.textS
        font.weight: Font.Medium
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        text: pill.name
    }
    PopoutText {
        id: percent
        role: "quiet"
        anchors.right: parent.right
        anchors.rightMargin: Sizes.spaceL + Sizes.spaceXXS
        anchors.verticalCenter: parent.verticalCenter
        opacity: pill.ink
        text: pill.muted ? "Muted" : (pill.silent ? "Silent · " : "") + Units.percent((pill.drag >= 0 ? pill.drag : pill.value) * 100)
        font.weight: pill.muted ? Font.Bold : Font.Normal
        font.features: ({ "tnum": 1 })
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        readonly property bool onPicture: containsMouse && !pressed && mouseX < pill.pictureZone
        // A press on the picture mutes unless it turns into a drag.
        property real tapX: -1

        function follow(x) {
            levelAnim.stop();
            pill.drag = pill.snap(Math.max(0, Math.min(1, (x - Sizes.spaceS) / (width - 2 * Sizes.spaceS))) * pill.maximum);
            pill.level = pill.drag / pill.maximum;
            pill.moved(pill.drag);
        }
        onPressed: mouse => {
            tapX = mouse.x < pill.pictureZone ? mouse.x : -1;
            if (tapX < 0)
                follow(mouse.x);
        }
        onPositionChanged: mouse => {
            if (!pressed)
                return;
            if (tapX >= 0 && Math.abs(mouse.x - tapX) < Sizes.spaceS)
                return;
            tapX = -1;
            follow(mouse.x);
        }
        onReleased: {
            if (tapX >= 0)
                pill.muteTapped();
            pill.drag = -1;
            pill.rise();
        }
        onCanceled: {
            pill.drag = -1;
            pill.rise();
        }
        onWheel: wheel => pill.set(pill.value + pill.maximum * (wheel.angleDelta.y > 0 ? 0.05 : wheel.angleDelta.y < 0 ? -0.05 : 0))
    }

    FocusRing {
        radius: Sizes.pill(pill.height)
    }
}
