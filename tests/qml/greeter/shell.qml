import QtQuick
import Quickshell
import Quickshell.Io

// Headless test: the greeter's screen against a stand-in greetd on a socket
// (fake_greetd.py: "anna" logs in with "right", "ben" with "right" and the code "4711"). `drift test`
// links every file of surfaces/greeter in next to this one and sets DRIFT_GREETER_* to its own
// passwd, sessions and state; nothing logs in, nothing is powered off (systemctl is a stub).
ShellRoot {
    TestRun {
        id: run
        patience: 8000
    }
    readonly property string greetdLog: Quickshell.env("DRIFT_GREETD_LOG")
    function calls() {
        return log.loaded ? log.text() : "";
    }

    FloatingWindow {
        implicitWidth: 1280
        implicitHeight: 800
        Greeter {
            id: g
            anchors.fill: parent
        }
    }
    FileView {
        id: log
        path: Quickshell.env("HOME") + "/calls.log"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
    }
    FileView {
        id: requests
        path: Quickshell.env("DRIFT_GREETD_LOG")
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
    }
    FileView {
        id: saved
        path: Quickshell.env("DRIFT_GREETER_STATE")
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
    }

    Component.onCompleted: run.steps([
        [() => g.users.length === 2 && g.sessions.length === 2, () => {
                run.check("the people who can log in, by uid", g.users.map(u => u.name).join() === "anna,ben", g.users);
                run.check("Drift's session first", g.sessions[0].file === "hyprland-drift.desktop" && g.sessions[0].name === "Hyprland (Drift)", g.sessions);
            }],
        [() => g.user?.name === "ben", () => {
                run.check("the remembered person and session are picked", g.session?.file === "hyprland.desktop", g.session);
                g.nextSession();
                run.check("the session pill takes the next, round", g.session?.file === "hyprland-drift.desktop", g.session);
                g.chooseUser(0);
                run.check("a tap on a person picks them", g.user?.name === "anna");
                g.field.text = "nope";
                g.submit();
            }],
        [() => g.message !== "" && !g.busy, () => {
                run.check("a wrong password says so in words", g.message === "Wrong password", g.message);
                run.check("and the field is empty again", g.field.text === "");
                run.check("the password never reached the log", requests.text().indexOf("nope") < 0);
                g.powerPressed("poweroff");
                run.check("power off waits for a second press", g.armed === "poweroff" && calls().indexOf("poweroff") < 0, calls());
                g.powerPressed("poweroff");
            }],
        [() => calls().indexOf("systemctl poweroff") >= 0, () => {
                run.check("the second press powers off", true);
                g.chooseUser(1);
                g.field.text = "right";
                g.submit();
            }],
        [() => g.question !== "", () => {
                run.check("a second question is asked in its words", g.question === "Code from the app:", g.question);
                run.check("an answer that may be seen is shown as typed", g.field.kind === "plain" && !g.busy, g.field.kind);
                g.field.text = "4711";
                g.submit();
            }],
        [() => g.launched !== null, () => {
                run.check("the right answers start the session picked", JSON.stringify(g.launched[0]) === '["start-hyprland-drift"]', g.launched);
                run.check("with its desktop name", g.launched[1].indexOf("XDG_SESSION_DESKTOP=Hyprland") >= 0, g.launched);
            }],
        [() => saved.loaded && saved.text().indexOf("hyprland-drift.desktop") >= 0, () => {
                const s = JSON.parse(saved.text());
                run.check("the person and session are remembered", s.user === "ben" && s.session === "hyprland-drift.desktop", s);
            }]
    ])
}
