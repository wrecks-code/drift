import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd
import "kit/qs"
import "kit/motion/motion.js" as M
import "kit/bar/clock.js" as Clock
import "kit/bar/dates.js" as Dates
import "greeter.js" as G

// The Drift greeter's screen: the wallpaper, the clock, a card with the people who can log
// in, the password and the session, and suspend / restart / power off. greetd does the logging in
// (Quickshell.Services.Greetd over $GREETD_SOCK); this only asks. The files it reads are set by
// `drift-greeter` (the look under $XDG_CONFIG_HOME/drift, its own state under /var/cache) and by
// the tests (DRIFT_GREETER_*).
Item {
    id: g

    readonly property string passwdFile: Quickshell.env("DRIFT_GREETER_PASSWD") || "/etc/passwd"
    readonly property string sessionDirs: Quickshell.env("DRIFT_GREETER_SESSIONS") || "/usr/local/share/wayland-sessions /usr/share/wayland-sessions"
    readonly property string stateFile: Quickshell.env("DRIFT_GREETER_STATE") || "/var/cache/drift-greeter/state.json"
    readonly property string iconDir: Quickshell.env("DRIFT_GREETER_ICONS") || "/var/lib/AccountsService/icons"

    readonly property var users: G.users(passwd.loaded ? passwd.text() : "")
    property var sessions: []
    property int userIndex: 0
    property int sessionIndex: 0
    readonly property var user: users[userIndex] ?? null
    readonly property var session: sessions[sessionIndex] ?? null
    readonly property var remembered: G.state(memory.loaded ? memory.text() : "")

    // The typed password waits here for greetd's first question; null once it is given.
    property var pending: null
    // A question greetd asks after the password (a second factor), shown above the field.
    property string question: ""
    property bool questionEcho: false
    property bool busy: false
    property string message: ""
    property string info: ""
    property string armed: ""
    // What the last login started (the tests read it): [argv, env].
    property var launched: null

    readonly property alias field: field
    readonly property alias card: card

    function preselect() {
        userIndex = G.pick(users, "name", remembered.user);
        sessionIndex = G.pick(sessions, "file", remembered.session);
    }
    onUsersChanged: preselect()
    onSessionsChanged: preselect()

    function chooseUser(i) {
        if (busy || i === userIndex)
            return;
        cancel();
        userIndex = i;
        field.text = "";
        message = "";
        field.input.forceActiveFocus();
    }
    function nextSession() {
        if (!busy)
            sessionIndex = G.next(sessionIndex, sessions.length);
    }

    function submit() {
        if (busy || !user)
            return;
        if (question !== "") {
            // The answer to greetd's further question.
            busy = true;
            question = "";
            Greetd.respond(field.text);
            field.text = "";
            return;
        }
        message = "";
        info = "";
        pending = field.text;
        busy = true;
        // After a failure or a cancel greetd is idle again: no cancel first, whose late answer
        // would read as the next login's.
        Greetd.createSession(user.name);
    }
    function cancel() {
        pending = null;
        question = "";
        busy = false;
        if (Greetd.state !== GreetdState.Inactive)
            Greetd.cancelSession();
    }
    function failed(text) {
        busy = false;
        pending = null;
        question = "";
        message = text;
        field.text = "";
        if (!M.reduced(DriftSettings.motion))
            shake.restart();
        field.input.forceActiveFocus();
    }

    Connections {
        target: Greetd
        function onAuthMessage(text, error, responseRequired, echoResponse) {
            if (error) {
                g.message = text;
                return;
            }
            if (!responseRequired) {
                g.info = text;
                return;
            }
            if (g.pending !== null) {
                const answer = g.pending;
                g.pending = null;
                Greetd.respond(answer);
                return;
            }
            g.question = text;
            g.questionEcho = echoResponse;
            g.busy = false;
            g.field.input.forceActiveFocus();
        }
        function onAuthFailure(text) {
            g.failed(G.failure(text));
        }
        function onError(text) {
            g.failed(text);
        }
        function onReadyToLaunch() {
            memory.setText(JSON.stringify({ user: g.user.name, session: g.session?.file ?? "" }) + "\n");
            const argv = G.argv(g.session?.exec ?? "");
            g.launched = [argv, G.environment(g.session)];
            // The greeter ends once greetd took the session (the tests stay to look).
            Greetd.launch(argv, G.environment(g.session), Quickshell.env("DRIFT_GREETER_STAY") !== "1");
        }
    }

    FileView {
        id: passwd
        path: g.passwdFile
        printErrors: false
    }
    FileView {
        id: memory
        path: g.stateFile
        printErrors: false
        onLoaded: g.preselect()
    }
    Process {
        id: listing
        running: true
        command: ["sh", "-c", 'for d in $1; do for f in "$d"/*.desktop; do [ -f "$f" ] && echo "@@$f" && cat "$f"; done; done; true', "sh", g.sessionDirs]
        stdout: StdioCollector {
            onStreamFinished: g.sessions = G.sessions(this.text)
        }
    }
    Process {
        id: power
    }
    // Who has a picture (AccountsService's icons): only those are loaded.
    property var faces: []
    Process {
        running: true
        command: ["sh", "-c", 'ls -1 "$1" 2>/dev/null; true', "sh", g.iconDir]
        stdout: StdioCollector {
            onStreamFinished: g.faces = this.text.split("\n").filter(n => n !== "")
        }
    }
    Timer {
        id: disarm
        interval: 4000
        onTriggered: g.armed = ""
    }
    function powerPressed(id) {
        if (armed !== id) {
            armed = id;
            disarm.restart();
            return;
        }
        armed = "";
        power.command = ["systemctl", id];
        power.running = true;
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // The wallpaper of the desktop, as `drift greeter install` copied it, blurred and dimmed.
    FileView {
        id: lookFile
        path: Paths.config + "/greeter.json"
        printErrors: false
    }
    readonly property string wallpaper: {
        const name = G.state(lookFile.loaded ? lookFile.text() : "").wallpaper ?? "";
        return name ? "file://" + Paths.config + "/" + name : "";
    }
    Rectangle {
        anchors.fill: parent
        color: Colours.surface
    }
    Image {
        anchors.fill: parent
        source: g.wallpaper
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        // The blur is a small picture stretched: no shader, so it draws under any compositor.
        sourceSize.width: 96
        smooth: true
    }
    Rectangle {
        anchors.fill: parent
        color: Colours.surface
        opacity: Colours.quietLevel
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.13
        spacing: Sizes.spaceS
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: Clock.time(clock.date, Ui.barLook)
            color: Colours.text
            font.family: DriftSettings.font
            // size-exempt: the login screen's clock, twice the largest display step
            font.pixelSize: Sizes.textDisplay * 2
            font.weight: Font.Bold
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: Dates.text(clock.date, "long", Ui.barLook)
            color: Colours.textSecondary
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textL
        }
    }

    PanelCard {
        id: card
        width: Math.min(parent.width - 2 * Sizes.spaceXL, Sizes.prompt)
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.42
        spacing: Sizes.spaceL
        onPressedInside: field.input.forceActiveFocus()
        transform: Translate {
            id: nudge
        }

        // Everyone who can log in; the one picked is larger and named.
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Sizes.spaceM
            // model-exempt: /etc/passwd is read once, when the greeter starts
            Repeater {
                model: g.users
                delegate: Item {
                    id: who
                    required property var modelData
                    required property int index
                    readonly property bool picked: index === g.userIndex
                    width: picked ? Sizes.buttonL * 2 : Sizes.buttonL * 1.25
                    height: width
                    objectName: "user-" + modelData.name
                    Rectangle {
                        anchors.fill: parent
                        radius: Sizes.circle(width)
                        color: who.picked ? Colours.accent : Colours.surface
                        border.width: who.picked ? 0 : 1
                        border.color: Colours.outlineVariant
                        clip: true
                        Text {
                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: (who.modelData.full || who.modelData.name).charAt(0).toUpperCase()
                            color: who.picked ? Colours.onAccent : Colours.text
                            font.family: DriftSettings.font
                            font.pixelSize: who.picked ? Sizes.textDisplayS : Sizes.textXL
                            font.weight: Font.Bold
                            visible: face.status !== Image.Ready
                        }
                        Image {
                            id: face
                            anchors.fill: parent
                            source: g.faces.indexOf(who.modelData.name) >= 0 ? "file://" + g.iconDir + "/" + who.modelData.name : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            visible: status === Image.Ready
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: g.chooseUser(who.index)
                    }
                }
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: G.shown(g.user)
            color: Colours.text
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textL
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            visible: g.question !== "" || g.info !== ""
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: g.question || g.info
            color: Colours.textSecondary
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
        }
        DriftInput {
            id: field
            width: parent.width
            kind: g.question !== "" && g.questionEcho ? "plain" : "secret"
            iconName: g.busy ? "hourglass_top" : "key"
            placeholderText: g.question !== "" ? "Answer" : "Password"
            error: g.message !== "" && !g.busy
            readOnly: g.busy
            onKeyPressed: ev => {
                if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                    g.submit();
                    ev.accepted = true;
                } else if (ev.key === Qt.Key_Escape) {
                    g.cancel();
                    field.text = "";
                    ev.accepted = true;
                }
            }
        }
        // What went wrong, in words (never by colour alone).
        Text {
            objectName: "message"
            width: parent.width
            visible: text !== ""
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: g.busy ? "" : g.message
            color: Colours.error
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
            font.weight: Font.Bold
        }
        PillButton {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: g.sessions.length > 0
            iconName: "desktop_windows"
            text: g.session?.name ?? ""
            onClicked: g.nextSession()
        }
    }

    SequentialAnimation {
        id: shake
        NumberAnimation { target: nudge; property: "x"; to: 12; duration: M.ms(DriftSettings.motion, 40); easing.type: Easing.OutQuad }
        NumberAnimation { target: nudge; property: "x"; to: -10; duration: M.ms(DriftSettings.motion, 70); easing.type: Easing.InOutQuad }
        NumberAnimation { target: nudge; property: "x"; to: 6; duration: M.ms(DriftSettings.motion, 60); easing.type: Easing.InOutQuad }
        NumberAnimation { target: nudge; property: "x"; to: -3; duration: M.ms(DriftSettings.motion, 50); easing.type: Easing.InOutQuad }
        NumberAnimation { target: nudge; property: "x"; to: 0; duration: M.ms(DriftSettings.motion, 40); easing.type: Easing.OutQuad }
    }

    // Suspend, restart, power off: a press arms one, the second runs it.
    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Sizes.spaceXL
        spacing: Sizes.spaceM
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: g.armed !== ""
            textFormat: Text.PlainText
            text: (G.POWER.find(p => p.id === g.armed) ?? {}).again ?? ""
            color: Colours.text
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
        }
        Repeater {
            model: G.POWER
            delegate: IconButton {
                required property var modelData
                objectName: "power-" + modelData.id
                iconName: modelData.icon
                text: modelData.text
                size: "l"
                on: g.armed === modelData.id
                onClicked: g.powerPressed(modelData.id)
            }
        }
    }

    Component.onCompleted: field.input.forceActiveFocus()
}
