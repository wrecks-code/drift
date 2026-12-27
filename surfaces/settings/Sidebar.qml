import QtQuick
import "kit/qs"
import "kit"
import "kit/motion"
import "nav.js" as Nav
import "parts/settings/search.js" as Search
import "kit/qs/listkeys.js" as ListKeys

// The settings app's sidebar: Drift's logo, a search field, then the pages in their groups. While
// something is typed, the groups give way to what matches (pages, and up to three lines on a page
// that matched, under it). Up and Down (Home, End) pick one, Enter opens it; the field keeps the focus.
// With nothing typed, Up and Down walk the pages and the open page's sections.
Item {
    id: bar

    required property var shell
    readonly property alias query: box.text
    readonly property var results: Search.search(shell.entries.filter(e => !e.hidden), shell.texts, query).slice(0, 40)
    // The result Enter opens: the first, until Up, Down, Home or End pick another.
    property int picked: 0
    // The list shown: the pages or the results. It follows the query once the other list has
    // faded out, so the two cross in Drift's motion.
    property bool showsResults: false
    Appear {
        id: listMotion
        shown: bar.showsResults === (bar.query !== "")
        cfg: Ui.motion
        // After this change has settled, not inside it (a binding loop on `present` else).
        onPresentChanged: if (!present)
            Qt.callLater(() => bar.showsResults = bar.query !== "")
    }
    onResultsChanged: picked = 0
    // Something typed: the search index is wanted now, not after its moment.
    onQueryChanged: if (query !== "")
        shell.indexWanted = true
    readonly property alias scrollBar: listBar

    function focusSearch() {
        box.input.forceActiveFocus();
        box.input.selectAll();
    }
    function reveal(item) {
        listBar.reveal(item.mapToItem(nav, 0, 0).y, item.height, Ui.spaceM);
    }
    // A page with its sections, as much of it as fits, the page's own line first.
    function revealPage(item) {
        listBar.reveal(item.mapToItem(nav, 0, 0).y, Math.min(item.height, list.height - 2 * Ui.spaceM), Ui.spaceM);
    }
    function setQuery(text) {
        box.text = text;
    }

    // The logo, as the app's heading.
    DriftLogo {
        id: logo
        x: Ui.spaceS
        height: Ui.iconXL
        wordmark: true
        color: Ui.surfaceText
    }

    // The search field.
    DriftInput {
        id: box
        y: logo.height + Ui.spaceL
        width: parent.width
        kind: "search"
        placeholderText: "Search settings"
        onKeyPressed: event => {
            const to = bar.query !== "" && [Qt.Key_Up, Qt.Key_Down, Qt.Key_Home, Qt.Key_End].includes(event.key) ? ListKeys.target({
                key: event.key,
                modifiers: event.modifiers,
                selected: bar.picked,
                count: bar.results.length
            }) : null;
            if (to) {
                bar.picked = to.select;
                event.accepted = true;
            } else if (bar.query === "" && (event.key === Qt.Key_Up || event.key === Qt.Key_Down) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier))) {
                // Nothing typed: Up and Down walk the side list, the open page's sections too.
                event.accepted = bar.shell.stepSidebar(event.key === Qt.Key_Down ? 1 : -1);
            } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && bar.results.length > 0) {
                bar.shell.openResult(bar.results[Math.max(0, Math.min(bar.results.length - 1, bar.picked))]);
                event.accepted = true;
            } else if (event.key === Qt.Key_Escape && box.text !== "") {
                box.text = "";
                event.accepted = true;
            }
        }
    }

    Flickable {
        id: list
        y: box.y + box.height + Ui.spaceS
        // The scrollbar takes its own strip at the right edge, never over an entry.
        width: parent.width - (listBar.visible ? listBar.width + Ui.spaceXS : 0)
        height: parent.height - y
        contentHeight: (bar.showsResults ? found.implicitHeight : nav.implicitHeight) + Ui.spaceM
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        // The pages, grouped.
        Column {
            id: nav
            visible: !bar.showsResults
            opacity: listMotion.o
            width: parent.width
            spacing: Ui.spaceXXS

            Repeater {
                model: Nav.groups

                delegate: Column {
                    id: group
                    required property string modelData
                    width: nav.width
                    spacing: Ui.spaceXXS
                    visible: bar.shell.sidebarEntries.some(e => e.group === modelData)

                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        leftPadding: Ui.spaceM
                        topPadding: Ui.spaceM
                        bottomPadding: Ui.spaceXXS
                        text: group.modelData
                        color: Ui.primary
                        font.family: Ui.fontFamily
                        font.pixelSize: Ui.textS
                        font.weight: Ui.fontWeightMedium
                        renderType: Text.NativeRendering
                    }

                    // model-exempt: the pages of a group, the same while the app runs; only a page's own sections fold, inside its row
                    Repeater {
                        model: bar.shell.sidebarEntries.filter(e => e.group === group.modelData)
                        delegate: Column {
                            id: pageItem
                            required property var modelData
                            readonly property bool selected: modelData.id === bar.shell.navId
                            width: group.width
                            spacing: Ui.spaceXXS
                            // A page opened from elsewhere (a link, `drift settings dock`) scrolls into view,
                            // and its sections with it as they fold open.
                            onSelectedChanged: if (selected)
                                Qt.callLater(bar.revealPage, this)
                            onHeightChanged: if (selected)
                                Qt.callLater(bar.revealPage, this)

                            NavItem {
                                readonly property var modelData: pageItem.modelData
                                width: group.width
                                entry: modelData
                                selected: pageItem.selected
                                off: bar.shell.isOffPage(modelData)
                                onPicked: bar.shell.open(modelData.id)
                            }

                            // The open page's sections, indented under it (a widget's page under
                            // the Bar); they fold open with the page, the one in view marked.
                            Fold {
                                id: sectionFold
                                width: parent.width
                                open: pageItem.selected && bar.shell.sections.length > 0
                                cfg: Ui.motion
                                spacing: Ui.spaceXXS
                                // The titles, kept while the list folds shut after the page has gone.
                                readonly property var live: pageItem.selected ? bar.shell.sections.map(c => c.title) : []
                                property var titles: []
                                onLiveChanged: if (live.length > 0)
                                    titles = live
                                // Shut all the way: no rows left behind for the pointer or the keys.
                                onShareChanged: if (share === 0 && !open)
                                    titles = []
                                onOpenChanged: if (!open && share === 0)
                                    titles = []

                                Repeater {
                                    model: sectionFold.titles
                                    delegate: NavItem {
                                        required property var modelData
                                        required property int index
                                        x: Ui.spaceXL
                                        width: parent.width - x
                                        entry: ({
                                                name: modelData,
                                                icon: ""
                                            })
                                        objectName: "navSection-" + index
                                        selected: index === bar.shell.sectionInView
                                        onSelectedChanged: if (selected)
                                            Qt.callLater(bar.reveal, this)
                                        onPicked: bar.shell.showSection(index)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // What the search found. Each row comes and goes in Drift's motion, kept by page
        // and hit, so a row that stays while the query grows keeps its place.
        KeyedModel {
            id: foundRows
            source: bar.results
            key: r => r.id + "|" + (r.hit ?? "") + "|" + (r.more ? 1 : 0)
        }
        Column {
            id: found
            visible: bar.showsResults
            opacity: listMotion.o
            width: parent.width
            spacing: Ui.spaceXXS

            EmptyState {
                visible: bar.results.length === 0
                width: parent.width
                topPadding: Ui.spaceL
                iconName: "search_off"
                text: "No matches"
            }
            Repeater {
                model: foundRows
                delegate: Item {
                    id: hitRow
                    required property string key
                    required property bool leaving
                    readonly property var modelData: foundRows.values[key]
                    width: found.width
                    height: Math.round(hitItem.height * Math.max(0, Math.min(1, hitMotion.room)))
                    clip: hitMotion.running

                    // In from the frame after it is made, as the bar's tray items (an Appear shown
                    // from the start stands there at once).
                    property bool arrived: false
                    Timer {
                        running: true
                        interval: 1
                        onTriggered: hitRow.arrived = true
                    }
                    Appear {
                        id: hitMotion
                        shown: hitRow.arrived && !hitRow.leaving
                        cfg: Ui.motion
                        onPresentChanged: if (!present && hitRow.leaving)
                            foundRows.done(hitRow.key)
                    }

                    NavItem {
                        id: hitItem
                        readonly property var e: bar.shell.entries.find(x => x.id === hitRow.modelData.id)
                        width: parent.width
                        opacity: hitMotion.o
                        scale: hitMotion.s
                        enabled: !hitRow.leaving
                        // A further row of the same page: the row alone, under the page's first.
                        entry: hitRow.modelData.more ? Object.assign({}, e, {
                            title: hitRow.modelData.hit,
                            icon: ""
                        }) : Object.assign({}, e, {
                            title: e.parent || e.on ? bar.shell.entries.find(x => x.id === (e.parent || e.on))?.title + " › " + e.name : e.title
                        })
                        hint: hitRow.modelData.more ? "" : hitRow.modelData.hit
                        selected: !hitRow.leaving && hitRow.modelData === bar.results[bar.picked]
                        onSelectedChanged: if (selected)
                            Qt.callLater(bar.reveal, this)
                        onPicked: bar.shell.openResult(hitRow.modelData)
                    }
                }
            }
        }
    }

    DriftScrollBar {
        id: listBar
        flickable: list
        anchors.right: parent.right
        y: list.y
        height: list.height
    }

    // One page in the list (a ListRow in the page colours): icon, name, and "Off" for a part switched
    // off here (words, not colour). The pointer lights it; a click opens the page.
    component NavItem: ListRow {
        id: item
        property var entry
        property bool off: false
        property string hint: ""
        signal picked

        size: hint !== "" ? "m" : bar.showsResults ? "s" : "xs"
        hoverFill: true
        iconName: entry.icon
        text: entry.title ?? entry.name
        description: hint
        descriptionElide: Text.ElideRight
        textOpacity: off ? Ui.quietLevel : 1
        textColor: Ui.surfaceText
        quietColor: Ui.surfaceVariantText
        fontFamily: Ui.fontFamily
        renderType: Text.NativeRendering
        onClicked: item.picked()
        Accessible.role: Accessible.PageTab
        Accessible.name: text + (off ? ", off" : "")
        Accessible.selected: selected

        trailing: Text {
            textFormat: Text.PlainText
            visible: item.off
            text: "Off"
            color: Ui.surfaceVariantText
            font.family: Ui.fontFamily
            font.pixelSize: Ui.textS
            renderType: Text.NativeRendering
        }
    }
}
