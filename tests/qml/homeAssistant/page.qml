import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"
import "parts/homeAssistant"

// Headless test: Home Assistant's card on the Notifications page with the real drift-home-assistant
// and a stand-in Home Assistant: a wrong token, signed in, connected, disconnected. The service is
// started here, as systemd would. tests/unit/test_home_assistant.py runs it.
ShellRoot {
    TestRun {
        id: run
    }
    Shot {
        id: shot
    }

    function byName(name, root) {
        for (const c of (root ?? page).children) {
            const r = c.objectName === name ? c : byName(name, c);
            if (r)
                return r;
        }
        return null;
    }
    function button(root) {
        return Array.from(root.children).reduce((found, c) => found ?? (c.clicked !== undefined && c.fits !== undefined ? c : button(c)), null);
    }
    readonly property Item device: byName("haDevice")
    readonly property Item token: byName("haToken")

    Item {
        width: 860
        height: 1200

        Settings {
            id: page
            width: parent.width
        }
    }
    Process {
        id: service
        command: [page.tool]
    }

    Component.onCompleted: run.steps([
        [() => token.visible, () => run.check("asks for address and token", byName("haAddress").visible && !device.visible)],
        () => byName("haCard").width = 860,
        () => shot.take(byName("haCard"), "1-off"),
        [() => shot.idle(), () => {
            byName("haAddress").value = Quickshell.env("DRIFT_TEST_URL");
            token.value = "wrong";
            token.accepted("wrong");
        }],
        [() => token.error !== "", () => run.check("a wrong token", token.error === "Home Assistant did not accept the access token", token.error)],
        () => shot.take(byName("haCard"), "2-refused"),
        [() => shot.idle(), () => {
            token.value = Quickshell.env("DRIFT_TEST_TOKEN");
            button(byName("haConnect")).clicked();
        }],
        [() => device.visible, () => run.check("signed in, the token gone from the page", !token.visible && token.value === "" && device.text === "Not connected" && device.description.startsWith("notify.mobile_app_"), device.description)],
        () => service.running = true,
        [() => device.text === "Connected", () => run.check("connected, by icon and word", device.iconName === "link")],
        () => shot.take(byName("haCard"), "3-connected"),
        [() => shot.idle(), () => page.known.change([page.tool, "disconnect"])],
        [() => token.visible, () => run.check("disconnected", !device.visible)],
        () => service.signal(15)
    ])
}
