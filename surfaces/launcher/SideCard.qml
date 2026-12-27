import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import "kit/motion"
import "kit/qs"
import "kit/motion/motion.js" as M
import "landing.js" as Landing

// One window from a side screen on Landing (Launcher.qml, mode "landing"): a still preview, icon
// and title, or the icon alone (Config.landingConf.cardStyle) at the screen edge it lives beyond. A click
// moves the window onto the empty workspace. Resting it is faded back; under the pointer it comes
// forward, steps in from the edge and gets a ring (shape, not colour).
Item {
    id: card
    required property var l
    required property var modelData
    required property int index
    // -1: card sits at the left edge (window on a screen to the left), 1: right edge.
    property int side: -1
    readonly property real s: l.s
    readonly property bool preview: Config.landingConf.cardStyle === "preview"
    readonly property bool iconOnly: Config.landingConf.cardStyle === "iconOnly"
    readonly property var tl: AppLookup.toplevelFor(modelData.address)
    // The app's picture, "" without one: its icon shows the first letter (AppIcon), the
    // empty preview the generic icon.
    readonly property string appIcon: IconFiles.path(AppLookup.resolveEntry(modelData.class, modelData.title, modelData.pid)?.icon ?? "")
    readonly property string appName: AppLookup.resolveEntry(modelData.class, modelData.title, modelData.pid)?.name ?? modelData.class
    // size-exempt: 16:9, the aspect of a window not measured yet; a ratio, no size
    readonly property real aspect: (modelData.size?.[0] ?? 16) / Math.max(1, modelData.size?.[1] ?? 9)
    // What flies to the centre when this card is picked (Launcher.qml, pullGhost).
    readonly property Item frameItem: preview ? frame : bg
    readonly property real pad: Sizes.spaceM * s
    // Which screen's column (0 = nearest); only names the probe file.
    property int col: 0
    // Workspace order: a little more room above the first window of the next workspace.
    readonly property real gapTop: modelData.wsBreak ? Sizes.spaceL * s : 0
    // On the workspace its screen shows now (kept live by the launcher while Landing is up).
    readonly property bool onShown: (l.shownWs[modelData.monitor] ?? -1) === modelData.workspace.id

    // Hover: a fade (micro) and a move (moveMs: none with "Reduce motion").
    property real hk: hover.hovered && l.shown ? 1 : 0
    property real hkMove: hk
    Behavior on hk {
        NumberAnimation {
            duration: M.microMs(Config.motion)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: M.microCurve(Config.motion)
        }
    }
    Behavior on hkMove {
        NumberAnimation {
            duration: M.moveMs(Config.motion)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: M.microCurve(Config.motion)
        }
    }

    // size-exempt: the side card's three widths (preview, icon only, text), scaled with the launcher (s)
    width: (preview ? 340 : iconOnly ? 76 : 300) * s
    // size-exempt: the side card's heights per kind, scaled with the launcher (s)
    height: gapTop + (preview ? frameSlot.height + 2 * pad + 30 * s : iconOnly ? 76 * s : 64 * s)

    Appear {
        id: cap
        shown: card.l.shown
        cfg: Config.motion
        index: card.index + 1
        unit: card.s
    }

    Item {
        id: body
        y: card.gapTop
        width: card.width
        height: card.height - card.gapTop
        opacity: cap.o * (Config.landingOpacity + (1 - Config.landingOpacity) * card.hk)
        scale: cap.s
        transform: Translate {
            // size-exempt: how far the card slides in and moves for a hotkey, scaled with the launcher (s)
            x: card.side * cap.travel * 56 * card.s - card.side * card.hkMove * 12 * card.s
        }

        // The card under its shadow; the ring around it stays outside the layer, which would clip it.
        Item {
            id: face
            anchors.fill: parent
            layer.enabled: Config.shadow || cap.blur > 0.001
            layer.effect: DriftShadow { driver: cap }

            Rectangle {
                id: bg
                anchors.fill: parent
                radius: (card.preview ? Sizes.radiusL : Sizes.radiusXL) * card.s
                color: card.l.panel
            }

            Item {
                id: frameSlot
                visible: card.preview
                x: card.pad
                y: card.pad
                width: card.width - 2 * card.pad
                // size-exempt: the preview's highest frame, scaled with the launcher (s)
                height: Math.min(190 * card.s, width / card.aspect)

                ClippingRectangle {
                    id: frame
                    width: Math.min(frameSlot.width, frameSlot.height * card.aspect)
                    height: width / card.aspect
                    anchors.centerIn: parent
                    radius: Sizes.radiusM * card.s
                    color: Colours.card

                    ScreencopyView {
                        id: shot
                        anchors.fill: parent
                        visible: !card.blank
                        captureSource: card.l.mapped && card.preview ? (card.tl?.wayland ?? null) : null
                        live: false
                        onHasContentChanged: if (hasContent)
                            probeTimer.restart()
                    }

                    ThumbPlaceholder {
                        visible: !shot.hasContent || card.blank
                        source: card.appIcon || Quickshell.iconPath("application-x-executable")
                    }
                }
            }

            AppIcon {
                visible: card.iconOnly
                anchors.centerIn: parent
                size: Sizes.appIconXL * card.s
                source: card.appIcon
                name: card.appName
                fontFamily: card.l.font
            }

            Row {
                visible: !card.iconOnly
                // size-exempt: the text's inset in the card, scaled with the launcher (s)
                x: card.preview ? card.pad + 4 * card.s : 14 * card.s
                y: card.preview ? frameSlot.y + frameSlot.height + Sizes.spaceS * card.s : (body.height - height) / 2
                // size-exempt: the text's inset in the card, scaled with the launcher (s)
                width: card.width - x - 14 * card.s
                spacing: (card.preview ? Sizes.spaceS : Sizes.spaceM) * card.s

                AppIcon {
                    id: ic
                    size: (card.preview ? Sizes.appIconS : Sizes.appIconM) * card.s
                    source: card.appIcon
                    name: card.appName
                    fontFamily: card.l.font
                    anchors.verticalCenter: parent.verticalCenter
                }

                Column {
                    width: parent.width - ic.width - parent.spacing
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1

                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        elide: Text.ElideRight
                        text: card.preview ? (card.modelData.title || card.appName) : card.appName
                        color: Colours.text
                        font.family: card.l.font
                        font.pixelSize: (card.preview ? Sizes.textS : Sizes.textM) * card.s
                        font.weight: Font.DemiBold
                    }
                    Text {
                        textFormat: Text.PlainText
                        visible: !card.preview && text !== "" && text !== card.appName
                        width: parent.width
                        elide: Text.ElideRight
                        text: card.modelData.title ?? ""
                        color: Colours.textSecondary
                        font.family: card.l.font
                        font.pixelSize: Sizes.textXS * card.s
                    }
                }
            }
        }

        // Under the pointer the thumbnails' one ring, on the workspace its screen shows now the same
        // ring at the quiet level (kit/qs PickRing).
        PickRing {
            target: face
            targetRadius: bg.radius
            picked: hover.hovered && card.l.shown
            current: card.onShown
        }
    }

    // A window that was never drawn since it opened (an app started silently on a hidden workspace
    // at login) gives an all-black still: sample it at 8x8 and show the icon instead.
    // Canvas can't load a grab's own itemgrabber: URL, so the sample goes through a tiny file in
    // the runtime dir (one per card slot, overwritten; the stamp in the URL defeats Qt's image cache).
    property bool blank: false
    property string probeUrl: ""
    // Where the probe's picture goes: $XDG_RUNTIME_DIR/drift/launcher.
    RuntimeDir {
        id: landingDir
        name: "launcher"
    }
    Timer {
        id: probeTimer
        interval: 150
        // A card is laid out before its window maps and stays after it closes: grabbing then only
        // logs "item is not attached to a window". The next capture asks again.
        onTriggered: shot.Window.window?.visible && shot.grabToImage(r => {
                const path = landingDir.file("landing-" + (card.side < 0 ? "left" : "right") + card.col + "-" + card.index + ".png");
                if (path === "")
                    return;
                if (!r.saveToFile(path))
                    return;
                card.probeUrl = "file://" + path + "?" + Date.now();
                probe.loadImage(card.probeUrl);
                if (probe.isImageLoaded(card.probeUrl))
                    probe.requestPaint();
            }, Qt.size(8, 8))
    }
    Canvas {
        id: probe
        // size-exempt: a probe drawn off sight to learn whether the card paints; no size on screen
        width: 8
        // size-exempt: a probe drawn off sight to learn whether the card paints; no size on screen
        height: 8
        opacity: 0.01 // colour-exempt: all but invisible, still laid out and drawn
        onImageLoaded: requestPaint()
        onPaint: {
            if (card.probeUrl === "" || !isImageLoaded(card.probeUrl))
                return;
            const ctx = getContext("2d");
            ctx.drawImage(card.probeUrl, 0, 0, 8, 8);
            card.blank = Landing.isBlank(ctx.getImageData(0, 0, 8, 8).data);
            unloadImage(card.probeUrl);
            card.probeUrl = "";
        }
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        onTapped: card.l.pull(card.modelData, card.frameItem)
    }
}
