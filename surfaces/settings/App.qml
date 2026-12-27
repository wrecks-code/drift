import QtQuick
import Quickshell
import Quickshell.Io
// Drop-in widgets' pages import the kit as qs.kit; Quickshell sets that module up for files
// loaded from file:// URLs only once one of the app's own files imports it.
import qs.kit
import "kit"
import "kit/qs"
import "kit/motion"
import "kit/motion/motion.js" as M
import "nav.js" as Nav
import "parts/settings"
import "parts/settings/search.js" as Search
import "kit/qs/listkeys.js" as ListKeys

// drift · Settings without its window (tests load it as it is): a sidebar of every Drift page,
// generated from the parts (kit/qs/Parts; groups and order: nav.js), and the page itself,
// parts/<id>/Settings.qml, drawn with the kit's rows (kit/Drift*.qml, kit/qs/Ui).
// Bar widgets sit under the Bar, drop-in widgets too ("widget:<folder>"). Parts
// that can be switched off, and every widget, get their switch at the top of their page.
Item {
    id: app

    function restoreLastGood() {
        if (restoreGood.running)
            return;
        const known = Object.keys(DriftSettings.stored).length > 0 ? ["--", JSON.stringify(DriftSettings.stored)] : [];
        restoreGood.failed = "";
        restoreGood.command = [DriftSettings.drift, "settings", "restore", "good"].concat(known);
        restoreGood.running = true;
    }
    Process {
        id: restoreGood
        property string failed: ""
        stdout: StdioCollector {
            id: restoreGoodOut
        }
        onExited: code => {
            if (code !== 0)
                restoreGood.failed = restoreGoodOut.text.trim() || "drift settings restore failed";
        }
    }

    // The page shown: a part's store id, "changed", "welcome", or "widget:<folder>" for a drop-in.
    property string current: Nav.first
    readonly property var entry: entries.find(e => e.id === current) ?? sidebarEntries[0] ?? null
    // The entry whose page is on screen: another part's for a part shown on its page (`on`).
    readonly property var host: entry?.on ? entries.find(e => e.id === entry.on) ?? entry : entry
    // The sidebar entry that is lit: a widget's page lights the Bar.
    readonly property string navId: host ? (host.parent || host.id) : ""
    function guestsOf(e) {
        return e && !e.on ? entries.filter(x => x.on === e.id) : [];
    }
    // Off in the side list: every part on the page is.
    function isOffPage(e) {
        return [e].concat(guestsOf(e)).every(x => x.optional && switches.isOff(x.part));
    }
    // Two page slots take turns: the new page loads in one and comes in with its
    // header, the old one leaves from the other, then is unloaded.
    property bool frontA: true
    readonly property PageSlot pageSlot: frontA ? slotA : slotB
    readonly property Loader pageLoader: pageSlot.loader
    // The rows of the current entry: the page's, or those of a part shown on it.
    readonly property Item page: entry?.on ? pageSlot.guests.find(g => g.entry.id === entry.id)?.page ?? null : pageLoader.item
    readonly property string pageError: pageLoader.status === Loader.Error ? "This page could not be loaded; `drift doctor` says why." : ""
    readonly property alias switches: switches
    // The open page's sections in the side list (Nav.sections); a widget's page has them
    // under the Bar, the entry it lights.
    readonly property var sections: entry ? Nav.sections(pageLoader.item?.sections, pageSlot.guests) : []
    // A section picked in the list (or with Up/Down) stays marked until the page is scrolled by hand.
    property int pickedSection: -1
    // The section in view, marked in the list; -1 above the first.
    readonly property int sectionInView: {
        if (pickedSection >= 0 && pickedSection < sections.length)
            return pickedSection;
        const y = scroller.contentY;
        const end = scroller.contentHeight - scroller.height - y < 1;
        // Read, so the mark follows a page that grows or folds a card.
        if (pageColumn.implicitHeight <= 0)
            return -1;
        // At the end of the page, the section under the pointer.
        const pointer = pageHover.hovered ? y + pageHover.point.position.y : -1;
        return Nav.sectionAt(sections.map((c, i) => sectionTop(i)), y + Ui.spaceXL * 2, end, pointer);
    }
    function sectionTop(i) {
        const c = sections[i];
        // A card of a page that has just been unloaded is no item any more.
        return c && typeof c.mapToItem === "function" ? c.mapToItem(pageColumn, 0, 0).y + pageColumn.y : 0;
    }
    // Scrolls the page to section `i` (-1: its top) in Drift's motion, and marks it.
    function showSection(i) {
        settling.stop();
        found.target = null;
        const to = sectionY(i);
        pickedSection = i;
        scrollMotion.stop();
        if (M.reduced(Ui.motion)) {
            scroller.contentY = to;
        } else {
            scrollMotion.to = to;
            scrollMotion.start();
        }
    }
    readonly property bool scrolling: scrollMotion.running
    NumberAnimation {
        id: scrollMotion
        target: scroller
        property: "contentY"
        duration: M.moveMs(Ui.motion)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: M.sizeCurve(Ui.motion)
    }
    // Up and Down with the focus on no control: through the side list, the open page's sections
    // included (Nav.walk). True: the key was the list's.
    function stepSidebar(by) {
        const n = sidebarEntries.length;
        const i = sidebarEntries.findIndex(e => e.id === navId);
        const to = Nav.walk(i, n, sectionInView, sections.length, by);
        if (!to)
            return true;
        if (to.page !== i)
            open(sidebarEntries[to.page].id);
        else
            showSection(to.section);
        return true;
    }
    // Where a page opens that has just loaded, or that is on screen already: at the part asked for
    // where that is shown on it, else at its top.
    function land() {
        if (pendingHit)
            return;
        if (restoreY >= 0)
            return restoreScroll();
        const at = entry?.on ? sections.findIndex(s => s.entry?.id === entry.id) : -1;
        if (at < 0 && scroller.contentY <= 0)
            return;
        // A page just loaded is still being laid out: there at once, and again as it grows.
        if (settling.running) {
            pickedSection = at;
            scroller.contentY = sectionY(at);
        } else {
            showSection(at);
        }
    }
    Timer {
        id: settling
        interval: 500
    }
    function sectionY(i) {
        return i < 0 ? 0 : Math.max(0, Math.min(scroller.contentHeight - scroller.height, sectionTop(i) - Ui.spaceXL));
    }
    readonly property alias sidebar: sidebar
    readonly property alias pageBar: pageBar
    readonly property alias undoLine: undoLine
    // A search hit (search.js `search`) to scroll to once its page is there.
    property var pendingHit: null
    // The row or card a search hit ringed, until the page is scrolled or left; for a row that is
    // not showing, what shows it ("Your own format: shown when Format is Your own").
    readonly property alias revealed: found.target
    readonly property alias revealNote: found.note

    signal closeRequested

    function open(id) {
        id = Nav.pageId(id);
        if (entries.some(e => e.id === id)) {
            pendingHit = null;
            pendingPage = "";
            pendingWords = "";
            restoreY = -1;
            if (id !== current) {
                // The page left goes on the history with where it was scrolled.
                back = back.concat([{ id: current, y: scroller.contentY }]).slice(-50);
                forward = [];
                viaLink = false;
            }
            current = id;
        } else {
            pendingPage = id;
        }
    }

    // The pages before this one (Alt+Left) and after it (Alt+Right), each { id, y }; `viaLink`:
    // this page was opened by a link on another, so a back arrow by its title leads there.
    property var back: []
    property var forward: []
    property bool viaLink: false
    // Where to scroll the page that comes back from the history, once it is loaded; -1: the top.
    property real restoreY: -1
    function goBack() {
        if (back.length === 0)
            return;
        const to = back[back.length - 1];
        forward = forward.concat([{ id: current, y: scroller.contentY }]);
        back = back.slice(0, -1);
        moveTo(to);
    }
    function goForward() {
        if (forward.length === 0)
            return;
        const to = forward[forward.length - 1];
        back = back.concat([{ id: current, y: scroller.contentY }]);
        forward = forward.slice(0, -1);
        moveTo(to);
    }
    function moveTo(to) {
        pendingHit = null;
        viaLink = false;
        restoreY = to.y;
        current = to.id;
    }

    // The page the app was closed on, opened again when `drift settings` names none:
    // `reopenLast` while that is still to do (shell.qml sets it; a page it names clears it).
    property bool reopenLast: false
    property bool lastRead: false
    StateDir {
        id: stateDir
        part: "settings"
    }
    FileView {
        id: lastFile
        path: stateDir.file("last-page")
        blockLoading: true
        printErrors: false
        onLoaded: {
            const id = text().trim();
            if (app.reopenLast && id !== "" && app.lastRead === false) {
                app.open(id);
                app.back = [];
            }
            app.lastRead = true;
        }
        onLoadFailed: app.lastRead = true
    }
    onCurrentChanged: {
        if (lastRead && current !== Nav.welcomeEntry.id)
            lastFile.setText(current);
        Qt.callLater(land);
    }
    // A page asked for before the parts (kit/qs/Parts) or drop-ins are read opens once it is there.
    property string pendingPage: ""
    property string pendingWords: ""
    onEntriesChanged: {
        if (pendingPage !== "" && entries.some(e => e.id === pendingPage))
            Qt.callLater(find, pendingPage, pendingWords);
    }
    // Opens page `id` at the row that `words` find on it (search.js `search` on that page alone), ringed;
    // at its top when they find none (`drift settings windows gaps`, the launcher).
    function find(id, words) {
        id = Nav.pageId(id);
        if (!String(words ?? "").trim())
            return open(id);
        const e = entries.find(x => x.id === id);
        // The words need the search index: read it now and find once it is there.
        if (e && !searchIndex.ready)
            indexWanted = true;
        if (!e || !searchIndex.ready) {
            pendingPage = id;
            pendingWords = words;
            return;
        }
        const r = Search.search([e].concat(guestsOf(e)), texts, words).find(x => x.hit !== "");
        if (r)
            openResult(r);
        else
            open(id);
    }
    function openResult(r) {
        open(r.id);
        pendingHit = r;
        Qt.callLater(reveal);
    }

    readonly property var entries: {
        const out = Parts.list.filter(p => p.page).map(p => Nav.entry(p, Parts.list));
        out.push(Object.assign({}, Nav.changedEntry, { file: Quickshell.shellDir + "/ChangedPage.qml" }));
        for (const w of UserWidgets.list)
            out.push(Nav.dropInEntry(w));
        return Nav.sort(out).concat([Nav.welcomeEntry]);
    }
    readonly property var sidebarEntries: entries.filter(e => !e.parent && !e.on && !e.hidden)

    // What search looks through (SearchIndex.qml, shared with the launcher).
    readonly property var texts: searchIndex.texts
    // Read a moment after the window is up, or at once when a search or a find needs it:
    // reading and parsing every page took the first second of every start.
    property bool indexWanted: false
    Timer {
        interval: 400
        running: true
        onTriggered: app.indexWanted = true
    }
    SearchIndex {
        id: searchIndex
        entries: app.entries.filter(e => !e.hidden)
        active: app.indexWanted
        onReadyChanged: if (ready && app.pendingPage !== "")
            Qt.callLater(app.find, app.pendingPage, app.pendingWords)
    }

    Switches {
        id: switches
    }

    // `drift apply` on every change of settings.json, also with the bar not running.
    SettingsApply {}

    // A DriftLink on a page.
    Connections {
        target: DriftNav
        function onPageRequested(id) {
            const from = app.current;
            app.open(id);
            app.viaLink = app.current !== from;
        }
        function onRowRequested(id, words) {
            app.find(id, words);
        }
    }

    // Tab moves the focus from control to control; Page Up/Down and Ctrl+Tab (Shift: back) the
    // page, the app's second axis (STANDARDS → Behaviour's key table). True if it was one.
    // kit/qs/listkeys.js: the pages are the entries of Page Up/Down (a page of one) and the second
    // axis of Ctrl+Tab, which stops at the ends here too; every other key is the focus's.
    function stepPageKey(key, modifiers) {
        const n = app.sidebarEntries.length;
        const i = app.sidebarEntries.findIndex(e => e.id === app.navId);
        const to = ListKeys.target({ key: key, modifiers: modifiers, selected: i, count: n, page: 1 });
        if (!to || (to.kind !== "page" && to.kind !== "section"))
            return false;
        const next = app.sidebarEntries[to.kind === "page" ? to.select : Math.max(0, Math.min(n - 1, i + to.by))];
        if (next)
            app.open(next.id);
        return true;
    }

    Keys.onPressed: event => {
        if ((event.key === Qt.Key_W || event.key === Qt.Key_Q) && (event.modifiers & Qt.ControlModifier)) {
            app.closeRequested();
            event.accepted = true;
        } else if (event.key === Qt.Key_Z && (event.modifiers & Qt.ControlModifier)) {
            // Ctrl+Z, Ctrl+Shift+Z: the last change back, or again.
            if (event.modifiers & Qt.ShiftModifier)
                undoLine.redo();
            else
                undoLine.undo();
            event.accepted = true;
        } else if (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) {
            sidebar.focusSearch();
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape) {
            app.closeRequested();
            event.accepted = true;
        } else if ((event.key === Qt.Key_Left || event.key === Qt.Key_Right) && (event.modifiers & Qt.AltModifier)) {
            if (event.key === Qt.Key_Left)
                app.goBack();
            else
                app.goForward();
            event.accepted = true;
        } else if ((event.key === Qt.Key_Up || event.key === Qt.Key_Down) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier | Qt.MetaModifier)) && app.stepSidebar(event.key === Qt.Key_Down ? 1 : -1)) {
            event.accepted = true;
        } else if (app.stepPageKey(event.key, event.modifiers)) {
            event.accepted = true;
        }
    }
    focus: true

    Rectangle {
        anchors.fill: parent
        color: Ui.surface
    }

    Sidebar {
        id: sidebar
        shell: app
        x: Ui.spaceM
        y: Ui.spaceM
        // size-exempt: the side list's width
        width: 288
        height: parent.height - 2 * Ui.spaceM
    }

    // Page
    Rectangle {
        id: pane
        x: sidebar.x + sidebar.width + Ui.spaceM
        y: Ui.spaceM
        width: parent.width - x - Ui.spaceM
        height: parent.height - 2 * Ui.spaceM
        radius: Ui.radiusM
        color: Ui.surfaceContainer
        clip: true

        // Where the pointer is over the page: the section it is on is marked at the page's end.
        HoverHandler {
            id: pageHover
        }

        Flickable {
            id: scroller
            anchors.fill: parent
            contentHeight: pageColumn.implicitHeight + 2 * Ui.spaceXL
            boundsBehavior: Flickable.StopAtBounds
            onMovementStarted: {
                found.target = null;
                app.pickedSection = -1;
                scrollMotion.stop();
                settling.stop();
            }
            onContentHeightChanged: {
                if (app.restoreY >= 0 && app.pageLoader.status === Loader.Ready)
                    app.restoreScroll();
                else if (settling.running && app.entry?.on)
                    app.land();
            }

            Column {
                id: pageColumn
                // Clear of the close button and the scrollbar on both sides while there is room; in a
                // narrow window the margins give way down to spaceXL (the title keeps clear of the button).
                // size-exempt: the page's narrowest width before the side list folds
                width: Math.min(Ui.contentMaxWidth, Math.max(pane.width - 2 * Ui.spaceXL - 2 * Ui.iconButtonSize, Math.min(560, pane.width - 2 * Ui.spaceXL)))
                x: Math.round((pane.width - width) / 2)
                y: Ui.spaceXL
                spacing: Ui.spaceL

                // settings.json does not parse or cannot be read: nothing is written over it.
                // Restore puts back the last settings.json that worked: the values the app read
                // last, or (when it never read a good one) the newest kept version. It folds open.
                Fold {
                    width: parent.width
                    open: DriftSettings.problem !== ""
                    cfg: Ui.motion

                    DriftCard {
                        width: parent.width

                        DriftNote {
                            id: unsaved
                            kind: "error"
                            text: "Changes are not saved. " + DriftSettings.problem + (restoreGood.failed !== "" ? " " + restoreGood.failed : "")

                            PillButton {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Restore the last version that works"
                                enabled: !restoreGood.running
                                onClicked: app.restoreLastGood()
                            }
                        }
                    }
                }

                // session.json is broken: its values stay, nothing is written to it.
                Fold {
                    width: parent.width
                    open: DriftSession.problem !== ""
                    cfg: Ui.motion

                    DriftCard {
                        width: parent.width

                        DriftNote {
                            kind: "error"
                            text: "Session state is not saved. " + DriftSession.problem
                        }
                    }
                }

                // The page with its header: the back arrows, the title, its actions, its
                // switch and the Display card leave and arrive with the page.
                Item {
                    id: pages
                    width: parent.width
                    height: app.pageSlot.height

                    PageSlot {
                        id: slotA
                        front: app.frontA
                    }
                    PageSlot {
                        id: slotB
                        front: !app.frontA
                    }
                }
            }

            // A search hit, ringed until the page is scrolled or left.
            Rectangle {
                id: found
                property Item target: null
                property string note: ""
                onTargetChanged: if (!target)
                    note = ""
                readonly property point at: target ? target.mapToItem(pageColumn, 0, 0) : Qt.point(0, 0)
                x: pageColumn.x + at.x - Ui.spaceXS
                y: pageColumn.y + at.y - Ui.spaceXS
                width: target ? target.width + 2 * Ui.spaceXS : 0
                height: target ? target.height + 2 * Ui.spaceXS : 0
                radius: Ui.radiusM
                // A fill that fades, not a ring: the keyboard focus owns the ring.
                color: Qt.alpha(Ui.primary, Ui.selectedLevel)
                opacity: ring.o
                Appear {
                    id: ring
                    shown: found.target !== null
                    cfg: Ui.motion
                }

                // What shows the row the hit is on, on the ring's top edge.
                Rectangle {
                    visible: found.note !== ""
                    anchors.right: parent.right
                    anchors.rightMargin: Ui.spaceL
                    y: -height / 2
                    width: Math.min(noteText.implicitWidth + 2 * Ui.spaceS, parent.width - 2 * Ui.spaceL)
                    height: noteText.implicitHeight + Ui.spaceXS * 2
                    radius: Ui.pill(height)
                    color: Ui.primary

                    Text {
                        textFormat: Text.PlainText
                        id: noteText
                        anchors.centerIn: parent
                        width: parent.width - 2 * Ui.spaceS
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: found.note
                        color: Ui.onPrimary
                        font.family: Ui.fontFamily
                        font.pixelSize: Ui.textS
                        renderType: Text.NativeRendering
                    }
                }
            }
        }

        // In the margin right of the page, below the close button.
        DriftScrollBar {
            id: pageBar
            flickable: scroller
            anchors.right: parent.right
            anchors.rightMargin: Ui.spaceXS
            y: Ui.spaceM + Ui.iconButtonSize + Ui.spaceS
            height: parent.height - y - Ui.spaceM
            onPressedChanged: if (pressed)
                found.target = null
        }
    }

    // One of the two page slots: the front one holds the page and its header and comes in; the
    // other leaves where it was on screen (the scroll goes back to the top for the new page) and
    // unloads. A slot keeps the entry it was opened for, so its header leaves as it was.
    component PageSlot: Item {
        id: ps
        property bool front: false
        property real leaveY: 0
        property var entry: null
        readonly property alias loader: pl
        readonly property alias displayCard: displayCard
        readonly property Item page: pl.item
        // The parts shown on this page, in the side list's order (Guest.qml).
        property var guests: []
        // Every DriftPage in the slot, for what is about the whole page: its reset, its links.
        readonly property var pages: [pl.item].concat(guests.map(g => g.page)).filter(p => p && p.changedKeys !== undefined)
        // Back to the defaults in one write, so one undo takes it back.
        function reset() {
            DriftSettings.setMany([].concat(...pages.map(p => p.changedKeys.map(k => [p.store, k, p.defaults[k]]))));
            for (const p of pages)
                p.revision++;
        }
        width: parent.width
        height: col.implicitHeight
        y: front ? 0 : leaveY
        enabled: front
        z: front ? 1 : 0
        visible: ap.present
        opacity: ap.o

        Column {
            id: col
            width: parent.width
            spacing: Ui.spaceL

            // After a link: back to the page it was on (Alt+Left). Else Bar › Time:
            // back to the page it belongs to. The leaving slot's names go, so a test or a
            // search finds the page's own.
            BackButton {
                objectName: ps.front ? "linkBack" : ""
                readonly property var to: ps.front && app.viaLink && app.back.length > 0 ? app.entries.find(e => e.id === app.back[app.back.length - 1].id) : null
                visible: !!to
                text: to?.title ?? ""
                onClicked: app.goBack()
            }
            BackButton {
                visible: !!ps.entry?.parent && !(ps.front && app.viaLink)
                text: app.entries.find(e => e.id === ps.entry?.parent)?.title ?? ""
                onClicked: app.open(ps.entry.parent)
            }

            // The page's name, its own action beside it: its keys back to their
            // defaults in one write while any differs. A quiet icon button with its words as the
            // tooltip, as the rest of the app's.
            Item {
                id: titleRow
                readonly property bool canReset: ps.pages.some(p => p.changedKeys.length > 0)
                // Short of the close button where the margin is narrower than it.
                width: parent.width - Math.max(0, Ui.spaceM + Ui.iconButtonSize + Ui.spaceS - (pane.width - pageColumn.x - pageColumn.width))
                implicitHeight: Math.max(pageTitle.implicitHeight, pageActions.height)

                Text {
                    id: pageTitle
                    textFormat: Text.PlainText
                    width: parent.width - (pageActions.width > 0 ? pageActions.width + Ui.spaceM : 0)
                    wrapMode: Text.WordWrap
                    text: ps.entry?.title ?? ""
                    color: Ui.surfaceText
                    font.family: Ui.fontFamily
                    font.pixelSize: Ui.textXXL
                    renderType: Text.NativeRendering
                }

                Row {
                    id: pageActions
                    anchors.right: parent.right
                    // On the title's first line.
                    y: Math.max(0, Math.round((pageTitle.font.pixelSize * 1.3 - height) / 2))
                    spacing: Ui.spaceXS

                    DriftIconButton {
                        objectName: ps.front ? "resetPage" : ""
                        visible: titleRow.canReset
                        iconName: "restart_alt"
                        text: "Reset this page"
                        onClicked: ps.reset()
                    }
                }
            }

            PageSwitch {
                width: parent.width
                shell: app
                entry: ps.entry
            }

            Fold {
                width: parent.width
                open: pl.status === Loader.Error
                cfg: Ui.motion

                DriftCard {
                    width: parent.width

                    DriftNote {
                        kind: "error"
                        text: "This page could not be loaded; `drift doctor` says why."
                    }
                }
            }

            DriftCard {
                width: parent.width
                visible: !!ps.entry?.dropIn && !ps.entry?.url

                DriftNote {
                    text: "No settings: this widget has no Settings.qml; docs/WIDGETS.md says how"
                }
            }

            // A bar widget's base option (`display`, kit/DriftDisplayCard.qml) above its own page,
            // for a widget that folds (`"display": true` in its part.json or a drop-in's widget.json).
            Loader {
                id: displayCard
                objectName: ps.front ? "displayCard" : ""
                readonly property var dropIn: ps.entry?.dropIn ? UserWidgets.find(ps.entry.dropIn) : null
                readonly property var part: !ps.entry ? null : dropIn ? { store: dropIn.storeId, defaults: dropIn.defaults, display: dropIn.display } : Parts.list.find(p => p.store === ps.entry.id && p.kind === "widget") ?? null
                width: parent.width
                active: !!part?.display
                visible: active
                sourceComponent: DriftDisplayCard {
                    store: displayCard.part?.store ?? ""
                    partDefaults: displayCard.part?.defaults ?? ({})
                }
            }

            Loader {
                id: pl
                width: parent.width
                onLoaded: {
                    item.width = Qt.binding(() => pl.width);
                    scroller.contentY = 0;
                    if (item.together !== undefined)
                        item.together = Qt.binding(() => ps.guests.length > 0);
                    // A page back from the history: where it was (once its rows are laid out).
                    Qt.callLater(app.land);
                    if (app.pendingHit)
                        Qt.callLater(app.reveal);
                }
            }

            // The parts shown on the page.
            Repeater {
                id: guestList
                model: app.guestsOf(ps.entry).map(e => e.id)
                delegate: Guest {
                    required property string modelData
                    shell: app
                    entry: app.entries.find(e => e.id === modelData) ?? null
                    onLoaded: Qt.callLater(app.land)
                }
                onItemAdded: ps.collect()
                onItemRemoved: Qt.callLater(ps.collect)
            }

            // One line of links for the whole page, where it holds more than one part.
            DriftRelated {
                visible: ps.guests.length > 0 && links.length > 0
                links: {
                    const here = ps.pages.map(p => p.store);
                    const all = ps.guests.length > 0 ? [].concat(...ps.pages.map(p => Array.from(p.relatedLinks))) : [];
                    return all.filter((l, i) => !here.includes(l.to) && all.findIndex(x => x.to === l.to) === i).slice(0, 3);
                }
            }
        }

        function collect() {
            const out = [];
            for (let i = 0; i < guestList.count; i++)
                if (guestList.itemAt(i))
                    out.push(guestList.itemAt(i));
            guests = out;
        }

        // In once its page is loaded (or could not be, or has none: the header says so).
        Appear {
            id: ap
            shown: ps.front && ps.entry !== null && pl.status !== Loader.Loading
            cfg: Ui.motion
            onSettled: shown => {
                if (!shown && !ps.front) {
                    pl.sourceComponent = undefined;
                    pl.source = "";
                    ps.entry = null;
                }
            }
        }
    }

    // The page to load for the current entry: the app's own Changed and Welcome pages, a drop-in's
    // Settings.qml (told where its values live), or a part's page file.
    Component {
        id: changedPage
        ChangedPage {
            shell: app
        }
    }
    Component {
        id: welcomePage
        Welcome {
            shell: app
        }
    }
    // Reloads only when the page itself changes, not each time the entries are worked out again.
    readonly property string pageKey: host ? host.id + "|" + (host.url || host.file || "") : ""
    onPageKeyChanged: show()
    Component.onCompleted: show()
    // Waits for the rows to be laid out as far as the place it scrolls to.
    function restoreScroll() {
        if (restoreY < 0 || scroller.contentHeight - scroller.height < restoreY)
            return;
        scroller.contentY = Math.max(0, Math.min(scroller.contentHeight - scroller.height, restoreY));
        restoreY = -1;
    }
    function show() {
        found.target = null;
        pickedSection = -1;
        scrollMotion.stop();
        // A search hit's glide still on its way would carry the next page off where it opens.
        pageBar.stopGlide();
        const e = host;
        // The page on screen leaves from where it is; the new one loads in the other loader.
        if (pageLoader.item || pageSlot.entry) {
            pageSlot.leaveY = -scroller.contentY;
            frontA = !frontA;
        }
        pageSlot.entry = e;
        settling.restart();
        if (!e) {
            pageLoader.source = "";
        } else if (e.id === "changed") {
            pageLoader.sourceComponent = changedPage;
        } else if (e.id === "welcome") {
            pageLoader.sourceComponent = welcomePage;
        } else if (e.dropIn) {
            const w = UserWidgets.find(e.dropIn);
            if (e.url)
                pageLoader.setSource(e.url, { store: e.id, defaults: w?.defaults ?? {} });
            else
                pageLoader.source = "";
        } else {
            pageLoader.source = e.pageUrl;
        }
    }

    // Scrolls to the row a search hit names (`mark`, its fixed text, inside the card titled `card`)
    // and rings it. A hidden row (search.js says what shows it), or a hit with no row of its own, rings
    // its card; a folded card opens first, and a page's own fold (`unfoldFor`) too. `where: "display"`: the Behaviour card above the page.
    function reveal() {
        const r = pendingHit;
        pendingHit = null;
        const root = r?.where === "display" ? pageSlot.displayCard.item : page;
        if (!r || (!r.mark && !r.card) || !root)
            return;
        const has = (c, s) => [c.title, c.text, c.description, c.hint, c.label].some(v => typeof v === "string" && v === s);
        const find = (item, test) => {
            for (const c of item.children ?? []) {
                if (test(c))
                    return c;
                const deeper = find(c, test);
                if (deeper)
                    return deeper;
            }
            return null;
        };
        const card = r.card ? find(root, c => c.title === r.card && c.collapsible !== undefined && c.group !== undefined) : null;
        if (card && card.collapsible && !card.expanded)
            card.expanded = true;
        // A row inside something the page folds (a monitor under Displays → Monitors): the
        // page opens it and says where to look.
        const within = typeof root.unfoldFor === "function" ? root.unfoldFor(r) : null;
        const row = r.mark ? find(within ?? card ?? root, c => has(c, r.mark)) : null;
        const target = row?.visible ? row : card?.visible ? card : null;
        if (!target)
            return;
        found.note = target === row || !r.when ? "" : (r.mark || r.hit) + ": " + r.when;
        const y = target.mapToItem(pageColumn, 0, 0).y + pageColumn.y;
        pageBar.glideTo(y - Ui.spaceXL * 2);
        found.target = target;
    }

    UndoLine {
        id: undoLine
        app: app
        anchors.bottom: pane.bottom
        anchors.bottomMargin: Ui.spaceL
        anchors.horizontalCenter: pane.horizontalCenter
    }

    DriftIconButton {
        anchors.top: pane.top
        anchors.right: pane.right
        anchors.margins: Ui.spaceM
        buttonSize: Ui.iconButtonSize
        iconName: "close"
        iconSize: Ui.iconM
        iconColor: Ui.surfaceText
        text: "Close"
        onClicked: app.closeRequested()
    }
}
