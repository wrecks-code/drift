import QtQuick
import Quickshell
import "kit"
import "kit/qs"
import "kit/qs/settings.js" as DS
import "kit/qs/store.js" as Store
import "kit/bar/widget.js" as W
import "changed.js" as Changed
import "parts/settings/search.js" as Search

// Settings → Changed: every setting that differs from its part's defaults.js, a card per
// page in the side list's order, each row with its label from the page, the value now at its right
// edge and the default under it, in the page's own words (changed.js), its reset, and a click
// to its page. Keys no part reads are not listed.
Column {
    id: page

    required property var shell
    // [{ store, name, file, defaults, keys }] of the pages with a changed key.
    readonly property var groups: {
        const out = [];
        for (const e of shell.entries) {
            const part = Parts.list.find(p => p.store === e.id);
            if (!part)
                continue;
            const defaults = Object.assign({}, part.kind === "widget" ? W.defaults : {}, part.defaults);
            const stored = DriftSettings.store(e.id);
            const keys = Object.keys(defaults).filter(k => DS.changed(stored[k], defaults[k]));
            if (keys.length > 0)
                out.push({ store: e.id, name: e.name, file: e.file, defaults: defaults, keys: keys });
        }
        return out;
    }

    // The JS modules a page imports, for the option lists it keeps there.
    function modulesOf(file, qml) {
        const out = {};
        for (const m of Search.jsImports(qml))
            out[m.alias] = Store.readNow(page, file.replace(/[^/]*$/, "") + m.file).text;
        return out;
    }

    width: parent?.width ?? 0
    spacing: Ui.spaceL

    DriftCard {
        visible: page.groups.length === 0
        DriftEmpty {
            width: parent?.width ?? 0
            iconName: "difference"
            text: "Every setting is at its default"
        }
    }

    Repeater {
        model: page.groups
        delegate: DriftCard {
            id: card
            required property var modelData
            readonly property var declared: Parts.list.find(p => p.store === modelData.store)?.settings ?? ({})
            readonly property var rows: {
                const qml = Store.readNow(page, modelData.file).text;
                return Search.rows(qml, declared, page.modulesOf(modelData.file, qml));
            }
            readonly property QtObject resets: QtObject {
                function isDefault(keys) {
                    return keys.every(k => !DS.changed(DriftSettings.store(card.modelData.store)[k], card.modelData.defaults[k]));
                }
                function resetToDefault(keys) {
                    DriftSettings.setMany(keys.map(k => [card.modelData.store, k, undefined]));
                }
            }
            objectName: "changed-" + modelData.store
            title: modelData.name

            Repeater {
                model: card.modelData.keys
                delegate: DriftRow {
                    id: row
                    required property string modelData
                    readonly property string key: modelData
                    readonly property var fallback: card.modelData.defaults[key]
                    readonly property string now: Changed.words(key, DriftSettings.store(card.modelData.store)[key], fallback, card.rows[key], card.declared[key])
                    readonly property string stock: Changed.words(key, fallback, fallback, card.rows[key], card.declared[key])
                    width: parent?.width ?? 0
                    text: Changed.label(key, card.rows)
                    description: now !== "" && stock !== "" && stock !== now ? "Default: " + stock : ""
                    resets: card.resets
                    resetKeys: [key]
                    // Resetting is what this page is for: the button is always there, the dot says nothing here.
                    resetInHeader: false
                    clickable: true
                    showChevron: true
                    onClicked: page.shell.open(card.modelData.store)

                    DriftLabel {
                        objectName: "changedValue"
                        width: Math.min(implicitWidth, row.width / 3)
                        wrapMode: Text.NoWrap
                        text: row.now !== "" && row.now !== row.stock ? row.now : "Changed"
                        color: Ui.surfaceVariantText
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    DriftIconButton {
                        objectName: "changedReset"
                        iconName: "restart_alt"
                        text: "Reset to default"
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: row.resetRequested()
                    }
                }
            }
        }
    }
}
