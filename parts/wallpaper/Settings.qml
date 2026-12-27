import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

// The wallpaper, how it fits and its rotation. The pictures are in Drift's session.json (DriftSession:
// the common one, and with "One per monitor" each monitor's own, by its Hyprland description), the
// rest are this page's settings; drift-wallpaper shows and rotates the picture, following both. An
// online source (Wallhaven) fills a cache folder the rotation takes from; the grid shows its recent ones.
DriftPage {
    id: page
    store: "driftWallpaper"
    defaults: D.defaults

    readonly property string current: DriftSession.value("wallpaperPath", "")
    readonly property bool online: v("source") !== "folder"
    // An online source's pictures shown so far (drift-wallpaper-source's cache).
    readonly property string folder: online ? Paths.cache + "/wallpapers/" + v("source") + "/shown" : v("folder") || current.replace(/\/[^/]*$/, "")
    readonly property bool rotating: v("rotate")
    readonly property bool perMonitor: v("perMonitor")

    // The monitor the grid picks for ("" = every monitor without its own picture): a key from
    // kit/qs/monitors.js, chosen with DriftMonitors.
    property string target: ""
    readonly property string targetOwn: perMonitor && target !== "" ? DriftSession.wallpaperOf(target) : ""
    readonly property string shown: targetOwn || current

    // A click on a picture: for every monitor, or for the one chosen with "One per monitor".
    function pick(picture) {
        DriftSession.setWallpaper(picture, perMonitor ? target : "");
    }

    DriftCard {
        title: "Picture"
        description: page.perMonitor ? "Pick one to show it on the monitor chosen below" : "Pick one to show it on every monitor"

        DriftSegments {
            page: page
            key: "perMonitor"
        }
        DriftMonitors {
            visible: page.perMonitor
            page: page
            single: true
            byKey: true
            writes: false
            text: "Picture for"
            firstLabel: "Every monitor"
            description: page.target === "" ? "Every monitor without a picture of its own" : "This monitor only"
            value: page.target
            onChosen: v => page.target = v
        }
        DriftRow {
            visible: page.targetOwn !== ""
            width: parent?.width ?? 0
            iconName: "undo"
            text: "Use the common picture"
            description: "This monitor shows the picture of every monitor again"
            clickable: true
            onClicked: DriftSession.setWallpaper("", page.target)
        }

        // Tab focuses the pictures, the arrow keys move the focus ring, Enter or Space picks:
        // picking is not bound to the arrows, or every step would change the desktop.
        Item {
            id: gallery
            objectName: "wallpaperPictures"
            width: parent?.width ?? 0
            // size-exempt: a wallpaper tile's least width
            readonly property int cols: Math.max(2, Math.floor((width + Ui.spaceS) / (180 + Ui.spaceS)))
            readonly property real tileW: (width - (cols - 1) * Ui.spaceS) / cols
            height: pictures.count > 0 ? grid.height : empty.height
            // The picture the keys are on.
            property int cursor: -1

            activeFocusOnTab: pictures.count > 0
            Accessible.role: Accessible.List
            Accessible.name: "Pictures"

            function shownIndex() {
                for (let i = 0; i < pictures.count; i++)
                    if (pictures.get(i, "filePath") === page.shown)
                        return i;
                return 0;
            }
            onActiveFocusChanged: if (activeFocus && (cursor < 0 || cursor >= pictures.count)) cursor = shownIndex()
            Keys.onPressed: event => {
                const last = pictures.count - 1;
                const step = ({ [Qt.Key_Left]: -1, [Qt.Key_Right]: 1, [Qt.Key_Up]: -cols, [Qt.Key_Down]: cols })[event.key];
                if (step !== undefined)
                    cursor = Math.max(0, Math.min(last, cursor + step));
                else if (event.key === Qt.Key_Home || event.key === Qt.Key_End)
                    cursor = event.key === Qt.Key_Home ? 0 : last;
                else if (Press.activates(event))
                    page.pick(pictures.get(cursor, "filePath"));
                else
                    return;
                event.accepted = true;
            }

            FolderListModel {
                id: pictures
                folder: page.folder !== "" ? "file://" + page.folder : ""
                nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.gif", "*.bmp", "*.avif", "*.jxl", "*.JPG", "*.JPEG", "*.PNG", "*.WEBP"]
                showDirs: false
                // An online source's: the newest first.
                sortField: page.online ? FolderListModel.Time : FolderListModel.Name
            }

            DriftEmpty {
                id: empty
                visible: pictures.count === 0
                width: parent.width
                text: page.online ? "No picture from the source yet: try Next picture" : page.folder === "" ? "No picture yet: set a folder below" : "No pictures in " + page.folder
            }

            Flow {
                id: grid
                width: parent.width
                spacing: Ui.spaceS

                Repeater {
                    model: pictures

                    delegate: Rectangle {
                        id: tile
                        required property string filePath
                        required property string fileName
                        required property int index
                        readonly property bool selected: filePath === page.shown

                        width: gallery.tileW
                        height: Math.round(width * 9 / 16)
                        radius: Ui.radiusM
                        color: Ui.surfaceContainerHighest
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: fileName
                        Accessible.checked: selected

                        // Keyboard focus: the ring around the picture the keys are on.
                        FocusRing {
                            target: gallery
                            show: gallery.cursor === tile.index
                            radius: tile.radius
                        }

                        Image {
                            anchors.fill: parent
                            anchors.margins: tile.selected ? Sizes.ringWidth : 0
                            clip: true
                            source: "file://" + tile.filePath
                            sourceSize.width: 360
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                        }

                        StateLayer {
                            hovered: hover.containsMouse
                            pressed: hover.pressed
                        }
                        // Selected: a ring and a check, never colour alone.
                        Rectangle {
                            visible: tile.selected
                            anchors.fill: parent
                            radius: parent.radius
                            color: "transparent"
                            border.width: Sizes.ringWidth
                            border.color: Ui.primary
                        }
                        Rectangle {
                            visible: tile.selected
                            x: parent.width - width - Ui.spaceS
                            y: Ui.spaceS
                            width: Ui.iconL + Ui.spaceXS
                            height: width
                            radius: Ui.circle(width)
                            color: Ui.primary
                            DriftIcon {
                                anchors.centerIn: parent
                                name: "check"
                                size: Ui.iconS
                                color: Ui.onPrimary
                            }
                        }

                        MouseArea {
                            id: hover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: page.pick(tile.filePath)
                        }
                    }
                }
            }
        }

        DriftAction {
            iconName: "skip_next"
            text: "Next picture"
            description: page.online ? "A new one from the source" : "The one after the current picture, as the rotation would pick it"
            command: DriftSession.nextWallpaperCommand
        }
        DriftAction {
            visible: page.online
            iconName: "bookmark_add"
            text: "Keep this one"
            description: "Copies the current picture into " + page.v("keepFolder")
            command: [Paths.tool("drift-wallpaper"), "keep"]
        }
    }

    DriftCard {
        title: "Look"

        DriftSegments {
            page: page
            key: "fit"
            description: "How the picture sits on the screen"
        }
        // Named effects: their names say it, a dropdown, no preview tiles.
        DriftSelect {
            page: page
            key: "transition"
            description: "How one picture gives way to the next"
        }
    }

    DriftCard {
        title: "Source"

        DriftSegments {
            page: page
            key: "source"
        }
        DriftFolderRow {
            visible: !page.online
            page: page
            key: "folder"
            text: "Folder"
            description: "Where the pictures come from; empty: the current picture's folder"
        }
        DriftToggle { visible: !page.online; page: page; key: "shuffle"; description: "Off: in name order" }
        DriftToggle { visible: !page.online; page: page; key: "subfolders" }
        // Wallhaven's own search syntax; the line names two of its most used tags to start from.
        DriftText {
            visible: page.online
            page: page
            key: "search"
            description: "Words like nature or minimalism; +tag to require, -tag to exclude"
        }
        DriftToggle {
            visible: page.online
            page: page
            key: "moreLikeKept"
            description: "Every other search is for a kept picture's tags"
        }
    }

    DriftCard {
        title: "Rotation"

        DriftToggle { page: page; key: "rotate"; description: page.online ? "With new pictures from the source" : "Through the pictures in the folder" }
        DriftSegments { page: page; key: "rotateMode"; visible: page.rotating }
        DriftSelect { page: page; key: "rotateIntervalSeconds"; visible: page.rotating && page.v("rotateMode") === "interval" }
        DriftTimeRow { page: page; key: "rotateAt"; visible: page.rotating && page.v("rotateMode") === "time"; text: "At"; description: "24-hour time; Up and Down step 15 minutes" }
    }

    DriftCard {
        visible: page.online
        title: "Advanced"
        collapsible: true
        expanded: false

        DriftFolderRow { page: page; key: "keepFolder"; text: "Keep pictures in"; description: "Where Keep this one copies the current picture" }
        DriftSegments { page: page; key: "shownLimit"; description: "Older ones from the source are deleted" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftOverview" }
        DriftLink { to: "driftDesktop"; description: "The right-click menu on the desktop that changes or keeps it" }
    }
}
