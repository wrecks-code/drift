import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Io
import "../../kit/qs"
import "../../kit/bar/duration.js" as Dur

// Quick Settings' top line: the picture and name of who is logged in, how long the machine
// has been up, and buttons for editing the tiles (while they show and are not edited),
// drift · Settings and the power page (Tab reaches them, Enter or
// Space press them). A two-line PopoutRow: the picture in front, the name and the uptime,
// the buttons at the end.
PopoutRow {
    id: user

    signal settingsRequested
    signal powerRequested
    signal editTilesRequested
    // Whether the "Edit tiles" pencil shows (Quick Settings: the tiles are shown, not in edit mode).
    property bool tilesEditable: false

    clickable: false
    pad: 0
    minHeight: Sizes.controlL
    leadingSize: Sizes.controlL
    text: user.fullName || user.login
    textItem.role: "title"
    description: user.upSeconds > 0 ? user.uptime(user.upSeconds) : ""

    readonly property string login: Quickshell.env("USER") || Quickshell.env("LOGNAME") || ""
    property string fullName: ""
    property real upSeconds: 0

    // The name from the passwd entry (its full name), the login name until it is read.
    Process {
        running: true
        command: ["getent", "passwd", user.login]
        stdout: StdioCollector {
            onStreamFinished: user.fullName = (text.split(":")[4] ?? "").split(",")[0]
        }
    }
    // AccountsService has a picture only for a user who picked one: asked first, so the Image never
    // tries a file that is not there (a "Cannot open" on every start).
    readonly property string picturePath: "/var/lib/AccountsService/icons/" + user.login
    property bool hasPicture: false
    Process {
        running: true
        command: ["test", "-f", user.picturePath, "-a", "-r", user.picturePath]
        onExited: code => user.hasPicture = code === 0
    }
    FileView {
        path: "/proc/uptime"
        onLoaded: user.upSeconds = parseFloat(text()) || 0
    }

    function uptime(s) {
        return "Up " + Dur.spoken(s * 1000, 2, "min");
    }

    leading: Component {
        ClippingRectangle {
            id: face
            width: Sizes.controlL
            height: width
            radius: Sizes.circle(height)
            color: Colours.card

            Image {
                id: picture
                anchors.fill: parent
                source: user.hasPicture ? "file://" + user.picturePath : ""
                sourceSize.width: 96
                sourceSize.height: 96
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
            MaterialIcon {
                anchors.centerIn: parent
                visible: picture.status !== Image.Ready
                name: "person"
                size: Sizes.iconXL
            }
        }
    }

    trailing: Component {
        Row {
            id: buttons
            spacing: Sizes.spaceXS

            IconButton {
                objectName: "tilesEdit"
                visible: user.tilesEditable
                size: "l"
                onCard: true
                iconName: "edit"
                text: "Edit tiles"
                tipAlign: Qt.AlignRight
                onClicked: user.editTilesRequested()
            }
            Repeater {
                model: [
                    {
                        icon: "settings",
                        name: "Settings"
                    },
                    {
                        icon: "power_settings_new",
                        name: "Power"
                    }
                ]

                delegate: IconButton {
                    id: button
                    required property var modelData
                    size: "l"
                    onCard: true
                    iconName: modelData.icon
                    text: modelData.name
                    tipAlign: Qt.AlignRight
                    onClicked: {
                        if (button.modelData.icon === "settings")
                            user.settingsRequested();
                        else
                            user.powerRequested();
                    }
                }
            }
        }
    }
}
