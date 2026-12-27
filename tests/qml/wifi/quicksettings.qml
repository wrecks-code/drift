import QtQuick
import Quickshell
import "kit/services"
import "parts/quickSettings"

// Headless test: Quick Settings' Wi-Fi page against the stand-in Network service: behind a
// captive portal a row "Sign in to <network>" on top, whose click hands the portal's page to the
// Quick Settings to open once it is closed; no row while there is no portal.
ShellRoot {
    Item {
        id: t

        property var ran: []

        TestRun {
            id: run
        }
        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        function all(o, pred, out) {
            if (!o)
                return out;
            if (pred(o))
                out.push(o);
            for (const c of (o.children || []))
                all(c, pred, out);
            return out;
        }
        function portalRow() {
            return all(page, o => String(o.text ?? "").startsWith("Sign in to") && o.clicked !== undefined, [])[0];
        }

        width: 400
        height: 600

        WifiPage {
            id: page
            width: 400
            onRun: cmd => t.ran = t.ran.concat([cmd])
        }

        // Waits for the page's rows, not a fixed time.
        Component.onCompleted: run.steps([[() => t.portalRow() !== undefined && t.all(page, o => o.text === "Home" && o.clicked !== undefined, []).length > 0, () => t.portal()]])
        function portal() {
            const row = t.portalRow();
            t.check("a sign-in row exists", !!row);
            t.check("hidden without a portal", !row.visible);
            t.check("the networks are listed", t.all(page, o => o.text === "Home" && o.clicked !== undefined, []).length === 1);

            Network.portalName = "WIFIonICE";
            Network.portal = true;
            t.check("shown behind a portal, with the network's name", row.visible && row.text === "Sign in to WIFIonICE", row.text);
            t.check("on top of the page", row.y < t.all(page, o => o.text === "Home" && o.clicked !== undefined, [])[0].mapToItem(page, 0, 0).y);
            row.clicked();
            t.check("a click opens the portal's page through Quick Settings", JSON.stringify(t.ran) === JSON.stringify([["xdg-open", "http://connectivity-check.example/"]]), JSON.stringify(t.ran));

            Network.portal = false;
            t.check("gone once signed in", !row.visible);

            // The cable, named on top while it is the connection in use.
            const cable = t.all(page, o => o.objectName === "cable", [])[0];
            t.check("no cable row on Wi-Fi alone", !!cable && !cable.visible);
            Network.wired = [{ device: "enp3s0", state: 100, connection: "Office", speed: 1000, ip: {} }];
            Network.ethernetConnected = true;
            t.check("the cable in use is named, with its speed", cable.visible && cable.current && cable.description === "Office · 1 Gbit/s", cable.description);
            Network.ethernetConnected = false;
            Network.wired = [];

            // An enterprise network asks with drift · Network's form, its choices as Segments.
            const forms = t.all(page, o => o.values !== undefined && o.submit !== undefined, []);
            t.check("each network's row has the shared join form, in its popout look", forms.length === 2 && forms.every(f => f.popout && !f.named), forms.map(f => f.popout).join());
            page.asking = Network.edu;
            page.askKind = "eap";
            const f = forms.find(x => x.open);
            f.more = true;
            const segs = t.all(f, o => o.picked !== undefined && o.keys !== undefined && o.visible, []);
            t.check("method and server check are Segments, in the form's words", segs.length === 2 && segs[0].keys.join() === "peap,ttls" && segs[1].keys.join() === "system,file,none" && segs[1].model[1].label === "A file", segs.map(s => s.keys.join()).join("|"));
            segs[1].picked("file");
            t.check("picking one sets the form's choice", f.ca === "file");
            page.asking = null;
        }
    }
}
