import QtQuick
import Quickshell
import Quickshell.Widgets
import "kit/qs"
import "kit"
import "clip.js" as C

// The selected entry in full: the picture as large as fits, the whole text (scrolls), a colour as
// a swatch, copied files as their pictures with names. A line at the foot says what it is.
Item {
    id: pv

    property var entry: null
    required property var history

    readonly property string kind: entry?.kind ?? ""
    // The panel's limit, and the height this entry needs within it: a small picture or a
    // short text gets a small card, not one padded out to the list's height.
    property real maxHeight: height
    readonly property real stageMax: maxHeight - 2 * Sizes.spaceL - foot.height - Sizes.spaceM
    readonly property real contentHeight: {
        if (kind === "image") {
            const w = entry?.width || 0, h = entry?.height || 0;
            return w > 0 && h > 0 ? h * Math.min(1, (width - 2 * Sizes.spaceL) / w) : stageMax;
        }
        if (kind === "file")
            return grid.height;
        if (kind === "binary")
            return binary.height + 2 * Sizes.spaceXL;
        return textCol.height;
    }
    // size-exempt: the preview's least height, so a one-line entry keeps a card
    readonly property real naturalHeight: Math.max(140, Math.ceil(contentHeight) + 2 * Sizes.spaceL + foot.height + Sizes.spaceM)
    readonly property string home: Paths.home

    onEntryChanged: {
        history.want(entry);
        history.wantText(entry);
    }

    Rectangle {
        anchors.fill: parent
        // A card inside the panel: radiusM (STANDARDS), the panel's own corners are radiusL.
        radius: Sizes.radiusM
        color: Colours.card
    }

    Item {
        id: stage
        x: Sizes.spaceL
        y: Sizes.spaceL
        width: pv.width - 2 * Sizes.spaceL
        height: pv.height - 2 * Sizes.spaceL - foot.height - Sizes.spaceM

        // A picture: whole, on a checkerboard so transparency shows.
        Item {
            anchors.fill: parent
            visible: pv.kind === "image"

            Image {
                id: big
                // Never larger than the picture is: cliphist tells its pixels.
                readonly property real natW: pv.entry?.width || stage.width
                readonly property real natH: pv.entry?.height || stage.height
                anchors.centerIn: parent
                width: Math.min(parent.width, natW)
                height: Math.min(parent.height, natH)
                source: pv.kind === "image" && pv.history.files[pv.entry.id] ? "file://" + pv.history.files[pv.entry.id] : ""
                sourceSize.width: Math.min(natW, Math.ceil(stage.width * 1.5))
                sourceSize.height: Math.min(natH, Math.ceil(stage.height * 1.5))
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false

                Canvas {
                    z: -1
                    readonly property rect r: Qt.rect((big.width - big.paintedWidth) / 2, (big.height - big.paintedHeight) / 2, big.paintedWidth, big.paintedHeight)
                    x: r.x
                    y: r.y
                    width: r.width
                    height: r.height
                    visible: big.status === Image.Ready
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d");
                        c.reset();
                        const s = 10;
                        for (let yy = 0; yy < height; yy += s)
                            for (let xx = 0; xx < width; xx += s) {
                                c.fillStyle = ((xx + yy) / s) % 2 === 0 ? Colours.surfaceHighest : Colours.surfaceHigh;
                                c.fillRect(xx, yy, s, s);
                            }
                    }
                }
            }
            Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                visible: big.status !== Image.Ready
                text: "Loading the picture…"
                color: Colours.textSecondary
                font.family: DriftSettings.font
                font.pixelSize: Sizes.textS
            }
        }

        // Text, links and colours: the whole text, a swatch above a colour.
        Flickable {
            id: textFlick
            anchors.fill: parent
            anchors.rightMargin: textFlickBar.visible ? textFlickBar.width + Sizes.spaceXS : 0
            visible: pv.kind === "text" || pv.kind === "link" || pv.kind === "colour"
            contentWidth: width
            contentHeight: textCol.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            Column {
                id: textCol
                width: textFlick.width
                spacing: Sizes.spaceL

                Rectangle {
                    visible: pv.kind === "colour"
                    width: parent.width
                    // size-exempt: the copied colour's swatch
                    height: 120
                    radius: Sizes.radiusM
                    color: pv.entry?.colour ?? "transparent"
                    border.width: 1
                    border.color: Colours.outlineVariant
                }
                Text {
                    width: parent.width
                    text: pv.entry && pv.history.textId === pv.entry.id ? pv.history.fullText : (pv.entry?.preview ?? "")
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere
                    color: Colours.text
                    font.family: Sizes.mono
                    font.pixelSize: Sizes.textS
                    lineHeight: 1.15
                }
            }
        }

        DriftScrollBar {
            id: textFlickBar
            flickable: textFlick
            slim: true
            visible: textFlick.visible && needed
            anchors.right: parent.right
            height: parent.height
        }

        // Copied files: their pictures in a grid, names under them.
        Flickable {
            id: fileFlick
            anchors.fill: parent
            anchors.rightMargin: fileFlickBar.visible ? fileFlickBar.width + Sizes.spaceXS : 0
            visible: pv.kind === "file"
            contentWidth: width
            contentHeight: grid.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            readonly property var paths: pv.kind === "file" ? pv.entry.paths : []
            readonly property int columns: paths.length <= 1 ? 1 : paths.length <= 4 ? 2 : 3
            readonly property real tile: (width - (columns - 1) * Sizes.spaceM) / columns

            Grid {
                id: grid
                columns: fileFlick.columns
                spacing: Sizes.spaceM

                // model-exempt: the files of the one entry shown, fixed for it
                Repeater {
                    model: fileFlick.paths.slice(0, 30)

                    delegate: Column {
                        required property string modelData
                        width: fileFlick.tile
                        spacing: Sizes.spaceSM

                        FileThumb {
                            width: parent.width
                            // size-exempt: room under a lone file's picture for its name
                            height: fileFlick.paths.length === 1 ? Math.min(pv.stageMax - 30, parent.width * 0.75) : parent.width * 0.7
                            path: parent.modelData
                            history: pv.history
                            crop: fileFlick.paths.length > 1
                        }
                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideMiddle
                            text: parent.modelData.split("/").pop()
                            textFormat: Text.PlainText
                            color: Colours.text
                            font.family: DriftSettings.font
                            font.pixelSize: Sizes.textS
                        }
                    }
                }
            }
        }

        DriftScrollBar {
            id: fileFlickBar
            flickable: fileFlick
            slim: true
            visible: fileFlick.visible && needed
            anchors.right: parent.right
            height: parent.height
        }

        // Data the picker can't show (a PDF, a sound): what it is.
        EmptyState {
            id: binary
            anchors.centerIn: parent
            visible: pv.kind === "binary"
            iconName: "draft"
            text: "No preview for this kind of data"
        }
    }

    Text {
        textFormat: Text.PlainText
        id: foot
        x: Sizes.spaceL
        y: pv.height - Sizes.spaceL - height
        width: pv.width - 2 * Sizes.spaceL
        elide: Text.ElideRight
        text: {
            const e = pv.entry;
            if (!e)
                return "";
            if (e.kind === "file")
                return (e.paths.length === 1 ? e.paths[0].replace(pv.home + "/", "~/") : e.paths.length + " files") + (e.mime ? "  ·  pastes as files" : "  ·  pastes as text");
            if (e.kind === "text" || e.kind === "link" || e.kind === "colour") {
                const t = pv.history.textId === e.id ? pv.history.fullText : e.preview;
                const lines = t.replace(/\n$/, "").split("\n").length;
                return C.subtitle(e, pv.home) + (C.subtitle(e, pv.home) ? "  ·  " : "") + t.length + " characters" + (lines > 1 ? ", " + lines + " lines" : "");
            }
            return C.title(e) + "  ·  " + C.subtitle(e, pv.home);
        }
        color: Colours.textSecondary
        font.family: DriftSettings.font
        font.pixelSize: Sizes.textS
    }
}
