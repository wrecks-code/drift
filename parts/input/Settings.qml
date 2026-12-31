import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D
import "xkb.js" as Xkb

// Keyboard & Mouse: how Hyprland takes input, and the cursor. Hyprland can't read the settings
// store, so every change runs `drift apply --reload`: it writes ~/.config/drift/input-settings.lua
// (loaded by hypr/drift/look.lua) and reloads Hyprland.
DriftPage {
    id: page
    store: "driftInput"
    hyprOptions: true
    defaults: D.defaults

    readonly property DriftApply applier: DriftApply { page: page }

    // XKB's list of layouts and variants, the same file on Arch and Ubuntu.
    property var allLayouts: []
    readonly property FileView xkbList: FileView {
        path: "/usr/share/X11/xkb/rules/evdev.lst"
        printErrors: false
        onLoaded: page.allLayouts = Xkb.parseLayouts(text())
    }
    // kbLayout: an array, like ["de", "us(intl)"]; [] is the system's layout.
    readonly property var layouts: page.v("kbLayout")
    property string query: ""
    readonly property var matches: Xkb.search(allLayouts, query, layouts, 6)
    function setLayouts(list) {
        page.set("kbLayout", list);
    }

    // A touchpad among Hyprland's pointers: only then the touchpad's own rows.
    property bool hasTouchpad: false
    readonly property HyprQuery devices: HyprQuery {
        what: ["devices"]
        onDone: r => {
            page.hasTouchpad = (r?.devices?.mice ?? []).some(m => /touchpad|trackpad/i.test(m.name));
            // Tablets lists pads and pens too; only the tablets themselves have a name.
            page.touchDevices = (r?.devices?.touch ?? []).concat(r?.devices?.tablets ?? []).map(d => d.name).filter(n => !!n);
        }
    }

    // Touchscreens and pen tablets Hyprland lists now, and each one's monitor: touchOutputs
    // holds { device, monitor }, no entry is all monitors. A stored device not connected stays listed.
    property var touchDevices: []
    readonly property var touchOutputs: page.v("touchOutputs")
    readonly property var touchRows: page.touchDevices.concat(page.touchOutputs.map(e => e.device).filter(n => !page.touchDevices.includes(n)))
    function touchMonitor(device) {
        return (page.touchOutputs.find(e => e.device === device) ?? {}).monitor ?? "";
    }
    function setTouchMonitor(device, monitor) {
        const rest = page.touchOutputs.filter(e => e.device !== device);
        page.set("touchOutputs", monitor ? rest.concat([{ device: device, monitor: monitor }]) : rest);
    }

    // The cursor themes installed for this user and for everyone.
    property string themeList: ""
    readonly property var cursorThemes: Xkb.cursorThemes(themeList, page.v("cursorTheme"))
    readonly property Process themes: Process {
        command: ["sh", "-c", 'for d in "$HOME/.local/share/icons"/* "$HOME/.icons"/* /usr/local/share/icons/* /usr/share/icons/*; do [ -d "$d/cursors" ] && basename "$d"; done; true']
        stdout: StdioCollector {
            onStreamFinished: page.themeList = text
        }
    }

    function installed(theme) {
        return page.themeList === "" || page.themeList.split("\n").includes(theme);
    }
    // The mirrored copy of a cursor theme comes and goes with "Left-handed", also with its reset.
    readonly property bool leftHanded: page.v("leftHanded")
    property bool open: false
    onLeftHandedChanged: {
        const theme = Xkb.cursorFor(page.v("cursorTheme"), page.cursorThemes, page.leftHanded);
        if (open && theme !== page.v("cursorTheme"))
            page.set("cursorTheme", theme);
    }

    // The pictures of the themes (cursor_preview.py, cached in ~/.cache/drift/cursors): { theme: { arrow, hand } }
    // with a path where the theme has one. A theme without one shows its name only.
    property var previews: ({})
    readonly property Process previewer: Process {
        stdout: SplitParser {
            onRead: line => {
                const c = line.split("\t");
                if (c.length === 3)
                    page.previews = Object.assign({}, page.previews, { [c[0]]: { arrow: c[1] !== "-" ? "file://" + c[1] : "", hand: c[2] !== "-" ? "file://" + c[2] : "" } });
            }
        }
    }
    // The command is set here, from the new list: a binding on cursorThemes may not have caught up yet.
    onThemeListChanged: {
        if (themeList === "")
            return;
        previewer.command = ["python3", Qt.resolvedUrl("cursor_preview.py").toString().replace("file://", ""), Paths.cache + "/cursors"].concat(Xkb.cursorThemes(themeList, page.v("cursorTheme")));
        previewer.running = true;
    }

    Component.onCompleted: {
        devices.run();
        themes.running = true;
        open = true;
    }

    DriftCard {
        id: keyboard
        title: "Keyboard"
        description: "The layouts every keyboard uses; a session starts on the first"

        DriftEmpty {
            visible: page.layouts.length === 0
            iconName: "keyboard"
            text: "None chosen here: the session uses the system's keyboard layout. Add one to choose your own"
        }

        DriftReorderList {
            id: layoutList
            width: parent.width
            model: page.layouts
            resets: page.resets
            resetKeys: ["kbLayout"]
            onReordered: indices => page.setLayouts(indices.map(i => page.layouts[i]))

            delegate: DriftReorderRow {
                required property var modelData
                reorderList: layoutList
                reorderEnabled: page.layouts.length > 1
                rowColor: keyboard.rowColor
                text: Xkb.label(page.allLayouts, modelData)
                description: modelData

                DriftRemoveButton {
                    visible: page.layouts.length > 1
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    onConfirmed: page.setLayouts(page.layouts.filter(l => l !== modelData))
                }
            }
        }

        DriftRow {
            text: "Add a layout"
            description: "Type a language or a country"
            below: DriftField {
                id: find
                width: parent ? parent.width : 0
                placeholderText: "German, French, US …"
                onTextEdited: page.query = text
            }
        }

        Repeater {
            model: page.matches
            delegate: DriftRow {
                required property var modelData
                width: parent?.width ?? 0
                clickable: true
                iconName: "add"
                text: modelData.label
                description: modelData.value
                onClicked: {
                    page.setLayouts(page.layouts.concat([modelData.value]));
                    find.text = "";
                    page.query = "";
                }
            }
        }

        DriftSegments {
            visible: page.layouts.length > 1
            page: page
            key: "layoutSwitch"
        }
        // slider-exempt: key repeat is tuned in fine steps, as every desktop's keyboard settings do
        DriftSlider { page: page; key: "repeatDelayMs"; description: "How long a key is held before it repeats" }
        DriftSlider { page: page; key: "repeatRate"; description: "Characters per second while a key is held" }
        DriftFieldRow {
            text: "Try it here"
            placeholderText: "Hold a key down"
        }
    }

    DriftCard {
        title: "Mouse"

        DriftSlider { page: page; key: "mouseSpeed"; description: "0 is the mouse's own speed" }
        DriftSegments {
            page: page
            key: "accelProfile"
            description: "Flat moves the pointer the same distance at any speed"
        }
        DriftSegments {
            page: page
            key: "mouseScrollPercent"
        }
        DriftToggle { page: page; key: "leftHanded"; description: "The right button clicks, the left opens menus" }
    }

    DriftCard {
        title: "Pointer"

        DriftSegments {
            page: page
            key: "followMouse"
            description: "Which window gets the keyboard"
        }
        DriftToggle { page: page; key: "noWarps"; description: "It stays put when a key moves you to another window" }
        DriftToggle {
            page: page
            key: "wrapPointer"
            visible: Quickshell.screens.length > 1
            description: "Leave on the left and come back on the right"
        }
    }

    DriftCard {
        visible: page.hasTouchpad
        title: "Touchpad"

        DriftSlider { page: page; key: "touchpadSpeed"; description: "0 is the touchpad's own speed" }
        DriftToggle { page: page; key: "naturalScroll"; description: "Content follows your fingers, like on a phone" }
        DriftToggle { page: page; key: "tapToClick"; description: "A light tap clicks" }
        DriftToggle { page: page; key: "disableWhileTyping" }
        DriftToggle { page: page; key: "twoFingerRightClick"; description: "Instead of pressing the touchpad's bottom right corner" }
        DriftSegments {
            page: page
            key: "touchpadScrollPercent"
        }
    }

    DriftCard {
        visible: page.touchRows.length > 0
        title: "Touch and pen"
        description: "Which monitor a touchscreen or pen tablet works on"

        Repeater {
            model: page.touchRows
            DriftMonitors {
                required property string modelData
                page: page
                key: "touchOutputs"
                single: true
                writes: false
                firstLabel: "All monitors"
                value: page.touchMonitor(modelData)
                text: page.touchDevices.includes(modelData) ? modelData : modelData + " (not connected)"
                onChosen: v => page.setTouchMonitor(modelData, v)
            }
        }
    }

    DriftCard {
        title: "Cursor"
        description: "Apps started from now on use it"

        DriftTiles {
            page: page
            key: "cursorTheme"
            text: ""
            options: Xkb.cursorTiles(page.cursorThemes, page.v("cursorTheme"), page.leftHanded).map(o => Object.assign(o, { label: page.installed(o.value) ? o.label : o.label + " (not installed)" }))
            preview: Row {
                readonly property var pictures: page.previews[parent.option.value] ?? null
                spacing: Ui.spaceM

                Image {
                    objectName: "cursorArrow"
                    visible: status === Image.Ready
                    width: Ui.iconXL
                    height: Ui.iconXL
                    fillMode: Image.PreserveAspectFit
                    sourceSize.height: Ui.iconXL * 2
                    source: parent.pictures?.arrow ?? ""
                }
                Image {
                    objectName: "cursorHand"
                    visible: status === Image.Ready
                    width: Ui.iconXL
                    height: Ui.iconXL
                    fillMode: Image.PreserveAspectFit
                    sourceSize.height: Ui.iconXL * 2
                    source: parent.pictures?.hand ?? ""
                }
            }
        }
        DriftSlider { page: page; key: "cursorSize" }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false

        DriftSelect {
            page: page
            key: "compose"
            description: "Then two keys make one character: ' and e make é"
        }
        DriftSegments {
            visible: page.v("compose") !== "caps"
            page: page
            key: "capsLock"
        }
        DriftToggle { page: page; key: "middleClickEmulation"; description: "Pressing left and right together clicks the middle" }
        DriftText { page: page; key: "kbModel"; description: "Usually empty. An XKB model name like pc105 for keyboards that need it" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftHypr" }
        DriftLink { to: "driftWorkspaces"; description: "The wheel and keys for workspaces" }
        DriftLink { to: "driftKeyboardLayout" }
        DriftLink { to: "driftKeys"; description: "Every key, and keys of your own" }
    }
}
