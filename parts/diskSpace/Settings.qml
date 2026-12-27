import QtQuick
import "../../kit"
import "../../kit/qs"
import "../diskSpace"
import "../../kit/bar/drives.js" as Drives
import "../../kit/bar"
import "defaults.js" as D
import "../../kit/bar/units.js" as Units

DriftPage {
    id: page
    store: "driftDiskSpace"
    defaults: D.defaults

    readonly property var drives: {
        revision;
        return Drives.merge(scan.found, Drives.readConfig(page.v("drives")));
    }
    function save(list) {
        page.set("drives", Drives.toConfig(list));
    }
    function update(id, change) {
        save(drives.map(d => d.id === id ? Object.assign({}, d, change) : d));
    }

    DriveScan {
        id: scan
        running: true
    }

    // The system drive (else the first one mounted) as it is now: "Value as" shows its numbers.
    readonly property var sample: drives.find(d => d.mount === "/" && d.mounted) ?? drives.find(d => d.mounted) ?? null
    readonly property var showModes: [{ label: "Always", value: "always" }, { label: "When above", value: "full" }, { label: "Off", value: "off" }]

    DriftCard {
        id: driveListCard
        title: "Drives"
        description: "The order here is the order in the bar"

        DriftReorderList {
            id: driveList
            width: parent.width
            model: page.drives
            resets: page.resets
            resetKeys: ["drives"]
            rowColor: driveListCard.rowColor
            onReordered: indices => page.save(indices.map(i => page.drives[i]))

            delegate: DriftReorderRow {
                id: row
                required property var modelData
                readonly property var d: modelData
                readonly property bool on: d.show !== "off" && d.mounted

                reorderList: driveList
            rowColor: driveListCard.rowColor
                text: d.mount === "/" ? "/  (system)" : d.mount
                description: d.mounted ? [d.model, Drives.long(d.size), d.fstype, Units.percent(d.fraction * 100) + " used"].filter(x => x).join("  ·  ") : "Not mounted right now" + (d.model ? "  ·  " + d.model : "")
                textColor: on ? Ui.surfaceText : Ui.surfaceVariantText

                // The drawn drive icon sits next to the drag handle, like the icons on the Quick Settings page.
                DriveIcon {
                    id: rowIcon
                    kind: row.d.kind
                    litColor: row.on ? Ui.primary : Ui.surfaceVariantText
                    width: 24
                    height: 24
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                }
                Component.onCompleted: rowIcon.parent = row.leading[0].parent

                // Name and mode beside the title, or below it when the row is too narrow for both:
                // then the name field takes a line of its own, the modes below it.
                readonly property bool stacked: width - 2 * Ui.rowPaddingH - 80 - (150 + modes.naturalWidth + forget.room + 2 * Ui.spaceS) < 180
                Item {
                    id: beside
                    width: row.stacked ? 0 : controls.implicitWidth
                    height: row.stacked ? 0 : controls.implicitHeight
                    visible: !row.stacked
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                }
                below: Item {
                    id: below
                    width: parent ? parent.width : 0
                    height: row.stacked ? controls.implicitHeight : 0
                    visible: row.stacked
                }

                Item {
                    id: controls
                    readonly property real gap: Ui.spaceS
                    parent: row.stacked ? below : beside
                    implicitWidth: row.stacked ? below.width : nameField.width + gap + modes.width + (forget.visible ? gap + forget.width : 0)
                    implicitHeight: row.stacked ? nameField.height + gap + modes.height : Math.max(nameField.height, modes.height, forget.visible ? forget.height : 0)

                    DriftField {
                        id: nameField
                        width: row.stacked ? below.width - (forget.visible ? forget.width + controls.gap : 0) : 150
                        y: row.stacked ? 0 : (controls.implicitHeight - height) / 2
                        text: row.d.name
                        placeholderText: Drives.defaultName(row.d)
                        maximumLength: 24
                        onEditingFinished: if (text.trim() !== row.d.name) page.update(row.d.id, { name: text.trim() })
                    }

                    DriftButtonGroup {
                        id: modes
                        x: row.stacked ? 0 : nameField.width + controls.gap
                        y: row.stacked ? nameField.height + controls.gap : (controls.implicitHeight - height) / 2
                        maximumWidth: row.stacked ? below.width : -1
                        size: "s"
                        model: page.showModes.map(m => m.label)
                        currentIndex: Math.max(0, page.showModes.findIndex(m => m.value === row.d.show))
                        onSelectionChanged: (index, selected) => {
                            if (selected && page.showModes[index].value !== row.d.show)
                                page.update(row.d.id, { show: page.showModes[index].value });
                        }
                    }

                    DriftRemoveButton {
                        id: forget
                        what: "Forget"
                        readonly property real room: visible ? width : 0
                        visible: !row.d.mounted
                        x: row.stacked ? below.width - width : modes.x + modes.width + controls.gap
                        y: row.stacked ? (nameField.height - height) / 2 : (controls.implicitHeight - height) / 2
                        onConfirmed: page.save(page.drives.filter(x => x.id !== row.d.id))
                    }
                }
            }
        }

        DriftSegments {
            page: page
            key: "threshold"
            description: "Leaves the bar again once it drops 2 points below"
            options: [80, 85, 90, 95].map(p => ({ label: Units.percent(p), value: p }))
        }
    }

    DriftCard {
        title: "Look"
        DriftSelect {
            page: page
            key: "style"
        }
        DriftSegments {
            page: page
            key: "unit"
            visible: page.v("style") !== "ring"
            options: [
                { label: page.sample ? Units.percent(page.sample.fraction * 100) + " used" : "% used", value: "percent" },
                { label: page.sample ? Drives.short(page.sample.avail) + " free" : "Space free", value: "free" }
            ]
        }
        DriftSegments {
            page: page
            key: "labels"
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftPerformanceMonitor" }
        DriftLink { to: "driftDrives"; description: "Mounting USB sticks and external drives when they are plugged in" }
    }
}
