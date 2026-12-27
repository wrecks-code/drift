import QtQuick
import Quickshell.Widgets
import "../motion/motion.js" as M
import "../qs"

// The rows every drift popout lists apps with: icon, name, value columns on the right, a thin
// meter under the name (`meters`), each a PopoutRow. Host-free: the host's look as `look` (kit/qs/look.js). rows: [{ name, icon, values: [..], fraction }].
// `columns` holds one sample text per value column, as wide as its widest value, so the columns
// line up from row to row. Every row has the same height, and the list is as tall as its rows or
// its empty line, sliding from one height to the next. It grows at once; a list that is
// measured over and over shrinks only after `settleMs` with fewer rows, so an app that drops out
// for a sample doesn't make the popout bob.
Item {
    id: list

    property var look: ({})
    property var rows: []
    property var columns: ["00.0%"]
    property string emptyText: "No apps right now"
    property string emptyIcon: "inbox"
    // Why the source of the rows failed (SourceProblem shows it, the empty line stays away).
    property string error: ""
    property bool meters: true
    property int settleMs: 0
    // What the rows are of (a tab): another one takes its height without waiting.
    property string view: ""
    // No rows yet, they are still being measured: the height stays until they are in.
    property bool measuring: false
    // Every value column in the same role (a list whose columns are equals, like up and down).
    property bool equalColumns: false
    // The rows it has room for; the most seen while it waits to shrink.
    property int room: 0
    property int least: 0
    property string shownView: ""
    property bool ready: false
    function nameOf(r) {
        return r.name ?? "?";
    }
    function fit() {
        if (rows.length === 0 && measuring)
            return;
        // As many as are drawn: two of one name are one row.
        const n = new Set(rows.map(nameOf)).size;
        if (n >= room || view !== shownView || settleMs === 0) {
            shrink.stop();
            room = n;
            shownView = view;
        } else if (shrink.running) {
            least = Math.max(least, n);
        } else {
            least = n;
            shrink.start();
        }
    }
    Timer {
        id: shrink
        interval: list.settleMs
        onTriggered: {
            list.room = list.least;
            list.fit();
        }
    }
    // Once for everything that changes together (a tab and its rows).
    onRowsChanged: if (ready)
        Qt.callLater(fit)
    onViewChanged: if (ready)
        Qt.callLater(fit)
    onMeasuringChanged: if (ready)
        Qt.callLater(fit)
    Component.onCompleted: {
        shownView = view;
        fit();
        ready = true;
    }

    readonly property real iconSize: list.look.iconL
    readonly property real colGap: Sizes.spaceM
    // Every row as tall (PopoutRow: the name, the meter a step under it, `pad` above and below).
    readonly property real rowH: Math.max(iconSize, nameProbe.implicitHeight + (meters ? Sizes.spaceXXS + Sizes.spaceXS + Sizes.meter : 0)) + Sizes.spaceS * 2

    property real tall: room > 0 ? room * rowH : error !== "" ? problem.implicitHeight : empty.implicitHeight
    Behavior on tall {
        enabled: list.ready && !M.reduced(list.look.motion)
        NumberAnimation {
            duration: M.moveMs(list.look.motion)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: M.sizeCurve(list.look.motion)
        }
    }
    implicitHeight: Math.round(tall)
    // Rows that come or go while the list slides stay inside it.
    clip: col.implicitHeight > implicitHeight

    PopoutText {
        id: nameProbe
        role: "body"
        visible: false
        text: "Xg"
    }

    // Bumped when a probe exists, so colWidth() bindings re-read it (itemAt() doesn't notify).
    property int probesReady: 0
    Repeater {
        id: colProbes
        model: list.columns
        onItemAdded: list.probesReady++
        PopoutText {
            required property var modelData
            required property int index
            role: list.columnRole(index)
            visible: false
            text: modelData
            font.features: { "tnum": 1 }
        }
    }
    // The first column is the one the list is sorted by: an item's line; the others quieter,
    // unless `equalColumns`.
    function columnRole(i) {
        return i === 0 || equalColumns ? "body" : "quiet";
    }
    function colWidth(i) {
        return probesReady >= 0 ? (colProbes.itemAt(i)?.implicitWidth ?? 0) : 0;
    }

    SourceProblem {
        id: problem
        look: list.look
        what: "the app list"
        error: list.error
    }

    EmptyState {
        id: empty
        visible: list.rows.length === 0 && list.error === ""
        width: parent.width
        iconName: list.emptyIcon
        text: list.emptyText
    }

    Column {
        id: col
        width: parent.width

        // An app that enters the list grows in, one that leaves shrinks away.
        KeyedColumn {
            width: parent.width
            source: list.rows
            key: list.nameOf
            cfg: list.look.motion ?? ({})

            // A two-line PopoutRow: the app's icon, its name, a meter under it and the
            // value columns at the end, laid out as every other popout row.
            delegate: PopoutRow {
                id: row
                required property var modelData
                readonly property var r: modelData
                clickable: false
                pad: Sizes.spaceS
                text: r.name ?? ""
                name: [text].concat(r.values ?? []).join(", ")
                leadingSize: list.iconSize
                minHeight: list.rowH

                // No icon: the app's first letter on a tile, so every row still has the same shape.
                leading: Component {
                    AppIcon {
                        size: list.iconSize
                        source: row.r.icon ?? ""
                        name: row.r.name ?? "?"
                        asynchronous: true
                        tile: true
                        tileColor: list.look.surfaceHighest
                        tileRadius: Sizes.radiusXS
                        color: list.look.textColor ?? Colours.text
                        fontFamily: list.look.fontFamily ?? DriftSettings.font
                    }
                }
                trailing: Component {
                    Row {
                        spacing: list.colGap

                        Repeater {
                            model: list.columns.length

                            PopoutText {
                                required property int index
                                role: list.columnRole(index)
                                width: Math.max(implicitWidth, list.colWidth(index))
                                horizontalAlignment: Text.AlignRight
                                text: row.r.values?.[index] ?? ""
                                wrapMode: Text.NoWrap
                                font.features: { "tnum": 1 }
                            }
                        }
                    }
                }
                // The meter of Disk Space's rows (MeterBar, Sizes.meter).
                below: MeterBar {
                    visible: list.meters
                    width: parent.width
                    height: Sizes.meter
                    fraction: row.r.fraction ?? 0
                    fillColor: list.look.surfaceText ?? Colours.text
                }
            }
        }
    }
}
