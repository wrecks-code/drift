import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import "../kit/motion"
import "../kit/qs"

// The bar's own widget "tray": the system tray. Items in hiddenTrayIds (Drift's session.json
// through DriftSession) sit behind a chevron that opens them in a
// popout. Right click on any item opens its menu there (for one behind the chevron below the
// icons, which stay), headed by its name and an eye button
// that hides it behind the chevron or brings it back (also on the Bar settings page). Items come
// and go with the Drift motion.
Item {
    id: slot

    property var bar: null
    property bool popoutOpen: false
    readonly property Component popout: overflow
    // Clicks between the icons do nothing; the icons and the chevron take their own.
    function activate() {
    }
    // One row of icons, the card just as wide as they are, under the chevron.
    // size-exempt: the hidden icons' popout, measured from the bar's icon with the cell and card insets the tray menu was drawn with
    readonly property real popoutWidth: hiddenItems.length * (BarLook.look.barIcon + 18) - 4 + 32

    readonly property var hiddenIds: DriftSession.value("hiddenTrayIds", [])

    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight

    readonly property bool moving: Array.from(row.children).some(c => c.natW !== undefined && c.present && c.implicitWidth !== Math.round(c.natW))
    // Passive items need no attention (StatusNotifierItem spec) and stay out, as on GNOME and KDE:
    // update-notifier registers three of them on Ubuntu. Reading status here keeps the binding live,
    // so an item that turns Active or NeedsAttention comes in.
    readonly property var items: SystemTray.items.values.filter(it => it.status !== Status.Passive)
    readonly property var hiddenItems: items.filter(it => slot.hiddenIds.indexOf(it.id) !== -1)

    function inRow(it) {
        return it.status !== Status.Passive && hiddenIds.indexOf(it.id) === -1;
    }

    // The item whose menu shows below the collapsed icons.
    property var menuItem: null
    onPopoutOpenChanged: if (popoutOpen)
        menuItem = null

    function openMenu(item, anchor) {
        if (popoutOpen && hiddenItems.indexOf(item) !== -1) {
            menuItem = menuItem === item ? null : item;
            bar.replacePopout({
                width: menuItem ? Math.max(popoutWidth, Sizes.popoutNarrow) : popoutWidth
            });
            return;
        }
        bar.togglePopout({
            key: "tray:" + item.id,
            anchor: anchor,
            title: "",
            width: Sizes.popoutNarrow,
            content: menuView,
            handle: item.menu,
            item: item
        });
    }
    // Hide behind the chevron, or bring back.
    function setHidden(id, hide) {
        DriftSession.set("hiddenTrayIds", hide ? hiddenIds.filter(i => i !== id).concat([id]) : hiddenIds.filter(i => i !== id));
    }

    // Items that arrive once the bar stands come in with the Drift motion; the ones already there
    // at start just stand.
    property bool settled: false
    Timer {
        running: true
        interval: 1500
        onTriggered: slot.settled = true
    }

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter

        // One delegate per tray item by its id (kit/qs KeyedModel), so a new icon animates in
        // alone, one whose app quits shrinks away, and the others stay as they are. An item that
        // is Passive or behind the chevron collapses to no width instead.
        KeyedModel {
            id: trayItems
            source: SystemTray.items.values
            key: it => it.id
        }
        Repeater {
            model: trayItems

            delegate: DriftReveal {
                id: reveal
                required property string key
                required property bool leaving
                // The item, kept while it leaves (null once its app's object is gone: the room
                // still closes).
                readonly property var modelData: trayItems.values[key] ?? null
                property bool arrived: !slot.settled
                shown: arrived && !leaving && !!modelData && slot.inRow(modelData)
                onGone: if (leaving)
                    trayItems.done(key)
                Timer {
                    running: true
                    interval: 1
                    onTriggered: reveal.arrived = true
                }
                cfg: BarLook.look.motion
                anchors.verticalCenter: parent.verticalCenter

                TrayIcon {
                    item: reveal.modelData
                    visible: reveal.present
                    onMenuRequested: (it, anchor) => slot.openMenu(it, anchor)
                }
            }
        }

        // The chevron: points down, up while its popout is open (the kit's IconButton, so it
        // has the hover fill, the focus ring and a name). No tooltip: the bar's window would cut it,
        // and the popout it opens shows what it holds.
        IconButton {
            id: chevronBox
            visible: slot.hiddenItems.length > 0
            width: visible ? BarLook.look.barIcon + Sizes.spaceSM : 0
            height: BarLook.look.barIcon
            anchors.verticalCenter: parent.verticalCenter
            iconName: slot.popoutOpen ? "expand_less" : "expand_more"
            iconSize: BarLook.look.barIcon
            iconColor: BarLook.look.textColor
            text: slot.popoutOpen ? "Hide the hidden icons" : "Show the hidden icons"
            showTip: false
            onClicked: slot.bar.togglePopout({
                key: slot.bar.slotId,
                anchor: chevronBox,
                width: slot.popoutWidth,
                content: overflow
            })
        }
    }

    Component {
        id: overflow
        Column {
            id: collapsed
            spacing: Sizes.spaceS

            // The icons there when it opens stand; one that arrives while it is open comes in, one
            // whose app quits leaves, as in the bar's row.
            property bool ready: false
            Component.onCompleted: Qt.callLater(() => collapsed.ready = true)

            Row {
                anchors.horizontalCenter: parent.horizontalCenter

                KeyedModel {
                    id: hiddenRows
                    source: slot.hiddenItems
                    key: it => it.id
                }
                Repeater {
                    model: hiddenRows

                    delegate: DriftReveal {
                        id: hiddenReveal
                        required property string key
                        required property bool leaving
                        required property int index
                        readonly property var modelData: hiddenRows.values[key] ?? null
                        property bool arrived: !collapsed.ready
                        shown: arrived && !leaving && !!modelData
                        onGone: if (leaving)
                            hiddenRows.done(key)
                        Timer {
                            running: true
                            interval: 1
                            onTriggered: hiddenReveal.arrived = true
                        }
                        cfg: BarLook.look.motion
                        leaveScale: 1
                        anchors.verticalCenter: parent.verticalCenter

                        // The gap before every icon but the first is part of it, so it comes and
                        // goes with the icon.
                        Item {
                            implicitWidth: icon.width + (hiddenReveal.index > 0 ? Sizes.spaceXS : 0)
                            implicitHeight: icon.height

                            TrayIcon {
                                id: icon
                                x: parent.implicitWidth - width
                                item: hiddenReveal.modelData
                                visible: hiddenReveal.present
                                width: implicitWidth + Sizes.spaceS
                                height: implicitHeight + Sizes.spaceS
                                onMenuRequested: (it, anchor) => slot.openMenu(it, anchor)
                            }
                        }
                    }
                }
            }

            PopoutDivider {
                visible: below.active
            }

            Loader {
                id: below
                width: collapsed.width
                active: slot.hiddenItems.indexOf(slot.menuItem) !== -1
                visible: active
                sourceComponent: TrayMenu {
                    handle: slot.menuItem?.menu ?? null
                    item: slot.menuItem
                    hidden: true
                    canHide: DriftSession.writable
                    onDone: slot.bar.closePopout()
                    // The menu leaves as it is; the row changes once it has gone.
                    onHideRequested: hide => {
                        const id = item.id;
                        slot.bar.afterClose(() => slot.setHidden(id, hide));
                    }
                }
            }
        }
    }

    Component {
        id: menuView
        TrayMenu {
            // The popout's own spec, kept while it leaves (strip.popout is already null then).
            handle: parent?.spec?.handle ?? null
            item: parent?.spec?.item ?? null
            hidden: !!item && slot.hiddenIds.indexOf(item.id) !== -1
            canHide: DriftSession.writable
            onDone: slot.bar.closePopout()
            // The menu leaves as it is; the row changes once it has gone.
            onHideRequested: hide => {
                const id = item.id;
                slot.bar.afterClose(() => slot.setHidden(id, hide));
            }
        }
    }
}
