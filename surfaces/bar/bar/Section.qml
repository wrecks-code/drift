import QtQuick
import Qt.labs.qmlmodels
import "../kit/qs"
import qs
import "../kit/bar/layout.js" as Layout

// One zone of the bar (left, centre or right): the items `ids` names, in order, a widget in a
// Slot, a separator or a spacer in a Mark. An id the bar doesn't know (yet: parts and drop-ins
// are read once the bar stands) and a hidden widget take no room. The space between them is one
// rule for the whole bar (Layout.arrange): two widgets side by side are the pill gap apart, and
// each Slot carries that gap before it itself (`lead`); room beyond that is a separator or a
// spacer the user placed. `room` is the width the zone may fill (BarStrip measures it), -1 for
// the centre: its spacers are as wide as a separator. The items sit side by side from x 0 on
// (placed here rather than by a Row, whose positions wait for a window). A side zone wider than
// its room even with every widget folded and dropped (BarStrip.refit, docs/WIDGETS.md "Narrow
// bars") is cut off at its inner end (`atEnd`: the right zone's inner end is its left one), so it
// never runs into the centre.
Item {
    id: section

    required property var strip
    property var ids: []
    property real room: -1
    property bool atEnd: false

    height: BarLook.pillHeight
    implicitWidth: offsets[offsets.length - 1] ?? 0
    width: room >= 0 ? Math.min(implicitWidth, Math.max(0, room)) : implicitWidth
    clip: width < implicitWidth
    readonly property real shift: atEnd ? width - implicitWidth : 0
    // Its width with every spacer at its least (a spacing): what it needs at the least.
    readonly property real least: cells.reduce((sum, c) => sum + (c.kind === "spacer" ? Config.groupGap : c.implicitWidth), 0)

    // The slots and marks in the order of `ids` (each knows its index there).
    readonly property var cells: Array.from(children).filter(c => c.cellIndex !== undefined).sort((a, b) => a.cellIndex - b.cellIndex)
    // Where each item starts, by its index in `ids`, and last where the zone ends.
    readonly property var offsets: {
        const out = [];
        let x = 0;
        for (const c of cells) {
            out[c.cellIndex] = x;
            x += c.implicitWidth;
        }
        out.push(x);
        return out;
    }
    readonly property var arranged: {
        const present = [];
        for (const c of cells)
            present[c.cellIndex] = c.shows ?? false;
        return Layout.arrange(ids, present);
    }
    function revealOf(i) {
        return cells.find(c => c.cellIndex === i)?.reveal ?? 1;
    }
    readonly property int spacers: ids.filter(i => i === "spacer").length
    readonly property real spacerWidth: {
        if (room < 0 || spacers === 0)
            return Config.groupGap;
        const fixed = cells.filter(c => c.kind !== "spacer").reduce((sum, c) => sum + c.implicitWidth, 0);
        return Math.max(Config.groupGap, Math.floor((room - fixed) / spacers));
    }

    // model-exempt: the ids change only when the bar layout is edited, and separators and spacers repeat, so a row has no key
    Repeater {
        model: section.ids

        delegate: DelegateChooser {
            role: "modelData"

            DelegateChoice {
                roleValue: "separator"
                delegate: Mark {
                    zone: section
                    x: section.shift + (section.offsets[cellIndex] ?? 0)
                    anchors.verticalCenter: parent?.verticalCenter
                }
            }
            DelegateChoice {
                roleValue: "spacer"
                delegate: Mark {
                    zone: section
                    x: section.shift + (section.offsets[cellIndex] ?? 0)
                    anchors.verticalCenter: parent?.verticalCenter
                }
            }
            DelegateChoice {
                delegate: Slot {
                    required property string modelData
                    required property int index
                    readonly property int cellIndex: index
                    readonly property var at: section.arranged[index] ?? ({})
                    x: section.shift + (section.offsets[index] ?? 0)
                    width: implicitWidth
                    strip: section.strip
                    slotId: modelData
                    def: section.strip.widget(modelData)
                    anchors.verticalCenter: parent?.verticalCenter
                    joinsBefore: at.joinsBefore ?? false
                    joinsAfter: at.joinsAfter ?? false
                    lead: at.close ? Config.pillGap : 0
                }
            }
        }
    }
}
