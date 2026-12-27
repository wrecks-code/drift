import QtQuick
import "kit/qs"
import "kit/bar"
import "kit/motion/motion.js" as M
import "kit/qs/scale.js" as S

// The OSD's card (one look, the surface styles went): a pill that fills with water up to the
// level, the app's or the drawn icon, the name and the value centred on it. Without a level (lock
// keys, keep awake) or for a track change: the icon and the text, the pill as wide as they
// are. The waterline moves from the value before to the new one as a slider's fill moves, on the way
// in too (`info.from`); with "Reduce motion" it stands at the level. The wave rolls on its own
// while the card shows (TimeFill). One size step (`size`) scales it.
Rectangle {
    id: c

    property var info: ({})
    property string size: "normal"
    property var motion: ({})

    // Size: the type, icons and gaps at Normal on the scales' steps, times the panel's
    // factor (kit/qs/scale.js `steps`) at every size.
    readonly property real k: S.step(size)
    readonly property var metrics: ({
            h: Math.round((Sizes.iconL + 2 * Sizes.spaceL) * k),
            w: Math.round(264 * k),
            pad: Math.round(Sizes.spaceL * k),
            icon: Math.round(Sizes.iconL * k),
            appIcon: Math.round(Sizes.iconM * k),
            gap: Math.round(Sizes.spaceM * k),
            font: Math.round(Sizes.textS * k),
            plainMax: Math.round((info?.kind === "track" ? 480 : 400) * k)
        })
    readonly property bool bar: (info.value ?? -1) >= 0
    readonly property string appSource: info.app ? apps.app(info.app).icon : ""
    readonly property bool hasApp: appSource !== ""
    // What it is (the app, else what changed) and its value or its text.
    // A track change: `title` is the track, `artist` its artist, `label` the player's name.
    readonly property bool media: info.kind === "track"
    readonly property string name: media ? (info.label || "") : (info.title || info.label || "")
    readonly property string valueText: media ? (info.title ?? "") : (info.text ?? "")
    readonly property string artist: media ? (info.artist ?? "") : ""
    // The layout shown, for the tests: the water pill, or a plain pill without a level.
    readonly property string layout: bar ? "waterPill" : "plain"

    // The water's level (0..1; -1: none).
    readonly property real level: bar ? info.value : -1
    // The level as drawn, and what it is the level of.
    property real shownLevel: 0
    property string shownName: ""
    // The waterline moves: the window keeps painting (KeepAlive).
    readonly property bool moving: levelAnim.running

    // A new value: the water moves to it from where it stands, or from the value before (`from`)
    // when the card is on its way in or showed something else.
    function restart(arriving) {
        levelAnim.stop();
        if (arriving || name !== shownName)
            shownLevel = info.from ?? Math.max(0, level);
        shownName = name;
        if (!bar)
            return;
        if (M.reduced(motion))
            shownLevel = level;
        else
            levelAnim.restart();
    }

    width: layout === "plain" ? Math.round(plainIcon.width + metrics.gap + Math.max(plainText.width, plainArtist.visible ? plainArtist.width : 0)) + 2 * metrics.pad : metrics.w
    height: metrics.h
    radius: Sizes.pill(height)
    color: DriftSettings.panel
    clip: true

    NumberAnimation {
        id: levelAnim
        target: c
        property: "shownLevel"
        to: c.level
        duration: M.moveMs(c.motion)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: M.sizeCurve(c.motion)
    }

    // The water across the pill, drained to the left: the timer's look (ProgressWater), a clear
    // body and a clear line at the level.
    TimeFill {
        anchors.fill: parent
        visible: c.bar
        kind: "water"
        level: c.shownLevel
        radius: c.radius
        amp: Sizes.spaceSM * c.k
        cfg: c.motion
        body: Colours.selected
        rim: Colours.text
    }

    AppInfo {
        id: apps
    }

    // The icon each layout shows: the app's own or the drawn one, at the layout's size.
    component OsdIcon: Item {
        id: oi
        objectName: "ink"
        property real px: c.metrics.icon
        width: px
        height: px
        Glyph {
            anchors.fill: parent
            kind: c.info.kind ?? ""
            level: c.info.level ?? 0
            flag: c.info.flag ?? false
            litColor: Colours.text
            visible: !c.hasApp && !c.media
        }
        AppIcon {
            anchors.centerIn: parent
            size: oi.px
            source: c.appSource
            // A player without an icon of its own: its first letter.
            name: c.media && !c.hasApp ? c.name : (c.info.app ?? "")
            visible: c.hasApp || c.media
        }
    }
    component Line: Text {
        objectName: "ink"
        textFormat: Text.PlainText
        font.family: DriftSettings.font
        font.pixelSize: c.metrics.font
        font.weight: Font.Medium
        color: Colours.text
        elide: Text.ElideRight
    }

    // Water pill: icon, name and value in one centred row over the water. Placed by hand, not by a
    // Row: a positioner lays out a frame later, and the tests measure at once.
    Item {
        visible: c.layout === "waterPill"
        anchors.fill: parent
        readonly property real gap: c.metrics.gap
        readonly property real x0: Math.round((c.width - pillIcon.width - gap - pillName.width - (pillValue.text === "" ? 0 : gap + pillValue.implicitWidth)) / 2)
        OsdIcon {
            id: pillIcon
            x: parent.x0
            y: Math.round((c.height - height) / 2)
            px: c.hasApp ? c.metrics.appIcon : c.metrics.icon
        }
        Line {
            id: pillName
            x: pillIcon.x + pillIcon.width + parent.gap
            anchors.verticalCenter: parent.verticalCenter
            text: c.name
            width: Math.ceil(Math.min(implicitWidth, c.metrics.w - 2 * c.metrics.pad - pillIcon.width - 2 * parent.gap - pillValue.implicitWidth))
        }
        Line {
            id: pillValue
            x: pillName.x + pillName.width + parent.gap
            anchors.verticalCenter: parent.verticalCenter
            text: c.bar ? c.valueText : ""
            color: Colours.textSecondary
            font.features: ({
                    "tnum": 1
                })
        }
    }

    // No level: the icon and the text, the pill as wide as they are. A track change: the title,
    // the artist under it in the quieter colour.
    Item {
        visible: c.layout === "plain"
        anchors.fill: parent
        readonly property real textW: Math.max(plainText.width, plainArtist.visible ? plainArtist.width : 0)
        readonly property real textH: plainText.height + (plainArtist.visible ? plainArtist.height : 0)
        OsdIcon {
            id: plainIcon
            x: c.metrics.pad
            y: Math.round((c.height - height) / 2)
        }
        Line {
            id: plainText
            x: plainIcon.x + plainIcon.width + c.metrics.gap
            y: Math.round((c.height - parent.textH) / 2)
            width: Math.ceil(Math.min(implicitWidth, c.metrics.plainMax))
            text: c.valueText
        }
        Line {
            id: plainArtist
            visible: c.media && c.artist !== ""
            x: plainText.x
            y: plainText.y + plainText.height
            width: Math.ceil(Math.min(implicitWidth, c.metrics.plainMax))
            text: c.artist
            color: Colours.textSecondary
            font.weight: Font.Normal
        }
    }
}
