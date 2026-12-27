import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"
import "parts/clipboard"

// Headless test: "Another machine" on the clipboard's settings page, with the real
// drift-clip-share on 127.0.0.1 and peer.py as the other machine: off, a wrong code typed, a code
// shown, paired, connected, unpaired. The service is started here, as systemd would.
// tests/unit/test_clip_share.py runs it.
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
        for (const c of root.children) {
            const r = c.clicked !== undefined && c.fits !== undefined ? c : button(c);
            if (r)
                return r;
        }
        return null;
    }
    readonly property string tool: Quickshell.env("HOME") + "/.local/bin/drift-clip-share"

    Item {
        width: 860
        height: 1200

        Settings {
            id: page
            width: parent.width
        }
    }

    Process {
        id: peer
        property string said: ""
        command: ["env", "DRIFT_HOME=" + Quickshell.env("HOME") + "/other", "python3", Quickshell.env("DRIFT_CLIP_PEER"), tool]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => peer.said += line + ";"
        }
        onStarted: write(byName("shareCode").text + "\n")
    }
    Process {
        id: service
        command: [tool]
    }

    Component.onCompleted: run.steps([
        [() => byName("shareShow") !== null, () => run.check("off: only the switch", !byName("shareShow").visible && !byName("shareJoin").visible && !byName("sharePaired").visible)],
        () => page.set("sharing", true),
        [() => byName("shareShow").visible, () => run.check("on: show a code or type one", byName("shareJoin").visible && !byName("sharePaired").visible)],
        // Its own width: Shot moves it to a stage that takes its size from it.
        () => byName("shareCard").width = 860,
        () => shot.take(byName("shareCard"), "1-unpaired"),
        [() => shot.idle(), () => byName("shareJoin").accepted("abcd efgh")],
        [() => byName("shareJoin").error !== "", () => run.check("half a code", byName("shareJoin").error === "That is not a complete code", byName("shareJoin").error)],
        () => button(byName("shareShow")).clicked(),
        [() => byName("shareCode").visible, () => run.check("a code", /^([A-Z2-7]{4}-){5}[A-Z2-7]{4}$/.test(byName("shareCode").text) && !byName("shareJoin").visible, byName("shareCode").text)],
        () => shot.take(byName("shareCard"), "2-code"),
        [() => shot.idle(), () => button(byName("shareShow")).clicked()],
        [() => !byName("shareCode").visible, () => run.check("Cancel takes it away", byName("shareJoin").visible)],
        () => button(byName("shareShow")).clicked(),
        [() => byName("shareCode").visible, () => peer.running = true],
        [() => byName("sharePaired").visible, () => run.check("paired, not connected", byName("sharePaired").text === "laptop" && byName("sharePaired").description === "Not connected" && !byName("shareShow").visible, byName("sharePaired").text)],
        () => shot.take(byName("shareCard"), "4-away"),
        [() => shot.idle(), () => service.running = true],
        [() => byName("sharePaired").description === "Connected", () => run.check("connected, by icon and word", byName("sharePaired").iconName === "link", byName("sharePaired").description)],
        () => shot.take(byName("shareCard"), "3-connected"),
        [() => shot.idle(), () => page.share.known.change([tool, "unpair"])],
        [() => byName("shareShow").visible, () => run.check("unpaired", !byName("sharePaired").visible)],
        () => service.signal(15),
        [() => peer.said.includes("got"), () => run.check("the other machine hears it", peer.said.endsWith("got F;"), peer.said)]
    ])
}
