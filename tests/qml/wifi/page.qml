import QtQuick
import Quickshell
import "kit"
import "kit/services"
import "parts/wifi" as Wifi

// Headless test: drift · Network's network rows against the stand-in Network service
// (Network.qml here, linked in as the kit's): an enterprise network's row asks for a user name
// and a password, the method and server check behind "More"; a WPA personal one only for its
// password; "Join another network" for a name, its security and password; the saved networks;
// the captive portal notice against a faked connectivity state. `drift test` runs it next to the prompt's test (shell.qml).
ShellRoot {
    Item {
        id: t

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
        // A text box by its hint.
        function box(form, hint) {
            return all(form, o => o.hint === hint && o.secret !== undefined, [])[0];
        }
        function inputs(form) {
            return all(form, o => o.echoMode !== undefined && o.cursorPosition !== undefined, []);
        }

        width: 600
        height: 800

        Shot {
            id: shot
        }

        Wifi.Settings {
            id: page
            width: 600
        }

        // Each step waits for what it checks: the page's rows built, the click's command run.
        function forms() {
            return t.all(page, o => o.values !== undefined && o.submit !== undefined, []);
        }
        Component.onCompleted: run.steps([[() => t.forms().length >= 3, () => t.rows()], [() => shot.idle(), () => t.portal()], [() => notice.opened.length >= 1, () => {
                    t.check("a click opens the portal's page", notice.opened.length >= 1 && notice.opened.every(c => c[0] === "xdg-open"), JSON.stringify(notice.opened));
                }]])

        function rows() {
            const all = t.all(page, o => o.values !== undefined && o.submit !== undefined, []);
            const forms = all.filter(f => !f.named);
            const other = all.find(f => f.named);
            t.check("a join row per network, one to join another", forms.length === 2 && !!other, all.length);
            t.check("closed at start", all.every(f => !f.visible));

            page.join(Network.edu);
            const f = forms.find(x => x.visible);
            t.check("enterprise row opens", !!f && f.eap);
            const e = t.inputs(f);
            t.check("name, user name, password, certificate file, domain", e.length === 5, e.length);
            t.check("no name asked for a network in reach", !t.box(f, "Network name").visible);
            t.check("user name in clear, password hidden", e[1].echoMode === TextInput.Normal && e[2].echoMode === TextInput.Password);
            t.check("method and server check folded", !t.box(f, "Certificate file, e.g. /etc/ssl/certs/uni.pem").parent.visible && !f.more);
            t.check("defaults: PEAP, system certificates", f.method === "peap" && f.ca === "system");
            t.check("nothing typed, no join", !f.ready);
            e[1].text = "alice@uni.example";
            e[2].text = "pw";
            t.check("user name and password, join", f.ready);
            f.more = true;
            f.method = "ttls";
            f.ca = "none";
            t.check("says the server is not checked", t.all(f, o => o.visible && String(o.text ?? "").indexOf("not checked") >= 0, []).length === 1);
            t.check("no domain without a check", !e[4].parent.visible);
            f.ca = "file";
            t.check("a certificate file needs its path", !f.ready);
            e[3].text = "/etc/ssl/certs/uni.pem";
            e[4].text = "radius.uni.example";
            t.check("path given, join", f.ready);
            f.submit();
            const s = Network.sent[0];
            t.check("enterprise join sent", Network.sent.length === 1 && s.ssid === "eduroam" && s.kind === "eap" && JSON.stringify(s.values) === JSON.stringify({
                identity: "alice@uni.example",
                password: "pw",
                method: "ttls",
                ca: "file",
                caCert: "/etc/ssl/certs/uni.pem",
                domain: "radius.uni.example"
            }), JSON.stringify(Network.sent));
            t.check("row closes after joining", page.asking === null && !f.visible);

            page.join(Network.home);
            const g = forms.find(x => x.visible);
            t.check("WPA personal row opens", !!g && !g.eap);
            const p = t.inputs(g);
            t.check("only the password", !p[1].parent.visible && p[2].parent.visible && p[2].echoMode === TextInput.Password);
            t.check("no More", !g.more && t.all(g, o => o.visible && o.text === "More", []).length === 0);
            p[2].text = "short";
            t.check("too short, no join", !g.ready);
            p[2].text = "correct horse";
            g.submit();
            t.check("PSK join sent", Network.sent.length === 2 && Network.sent[1].kind === "psk" && Network.sent[1].values.password === "correct horse", JSON.stringify(Network.sent[1]));

            page.join(Network.edu);
            t.check("enterprise row starts empty again", t.inputs(forms.find(x => x.visible)).every(i => i.text === "") && forms.find(x => x.visible).ca === "system");
            page.asking = null;

            // A signal change (here one that would swap the two) or a new network keeps
            // the open row as it is: same form, the text typed so far, the focus.
            page.join(Network.home);
            const open = forms.find(x => x.visible);
            const typed = t.inputs(open)[2];
            typed.text = "half typ";
            typed.forceActiveFocus();
            const focused = typed.activeFocus;
            const before = Network.sortedNetworks;
            Network.edu.signalStrength = 0.1;
            Network.home.signalStrength = 0.95;
            Network.wifiNetworks = Network.wifiNetworks.concat([Network.attic]);
            const now = t.all(page, o => o.values !== undefined && o.submit !== undefined && !o.named && o.visible, []);
            t.check("a signal change keeps the open row: same form, text and focus", now.length === 1 && now[0] === open && typed.text === "half typ" && typed.activeFocus === focused, [now.length, now[0] === open, typed.text, typed.activeFocus, focused].join());
            t.check("... the list held while it asks, a new network not yet", Network.sortedNetworks === before, Network.sortedNetworks.map(n => n.name).join());
            page.asking = null;
            t.check("closed: by signal again, the new network in", Network.sortedNetworks.map(n => n.name).join() === "Home,Attic,eduroam", Network.sortedNetworks.map(n => n.name).join());
            Network.wifiNetworks = [Network.edu, Network.home];
            Network.edu.signalStrength = Network.home.signalStrength = 0.6;

            // Join another network: name, security, password.
            page.hiddenOpen = true;
            t.check("join another opens", other.visible && forms.every(x => !x.visible));
            const name = t.box(other, "Network name"), pw = t.box(other, "Password"), un = t.box(other, "User name");
            t.check("asks the name, then a password (default security)", name.visible && pw.visible && !un.visible && other.security === "psk");
            t.check("nothing typed, no join", !other.ready);
            name.text = "Attic";
            t.check("a name and no password, no join", !other.ready);
            other.security = "open";
            t.check("open: the name is enough, no password asked", other.ready && !pw.visible);
            other.security = "eap";
            t.check("enterprise: user name and password", un.visible && pw.visible && !other.ready);
            un.text = "bob";
            pw.text = "pw";
            t.check("enterprise filled in, join", other.ready);
            other.security = "psk";
            pw.text = "attic-password";
            other.submit();
            const h = Network.sent[2];
            t.check("hidden join sent with name, security and password", Network.sent.length === 3 && h.kind === "hidden" && h.values.ssid === "Attic" && h.values.security === "psk" && h.values.password === "attic-password", JSON.stringify(h));
            t.check("its line says it is joining", t.all(other, o => o.visible && o.text === "Joining Attic …", []).length === 1);
            Network.finishHidden(1, "No network with this name is in reach.");
            t.check("stays open with why it failed", page.hiddenOpen && t.all(other, o => o.visible && o.text === "No network with this name is in reach.", []).length === 1);
            other.submit();
            Network.finishHidden(0, "");
            t.check("closes once joined", !page.hiddenOpen && !other.visible);
            page.hiddenOpen = true;
            t.check("opens empty again, no old line", name.text === "" && pw.text === "" && other.status === "");
            page.hiddenOpen = false;

            // Saved networks: out of reach too, forget, join by itself.
            const saved = t.all(page, o => o.title === "Saved networks" && o.collapsible !== undefined, [])[0];
            t.check("saved networks are not folded (only Advanced folds)", !!saved && !saved.collapsible);
            const flat = t.all(saved, o => o.text === "Holiday flat" && o.description !== undefined, [])[0];
            t.check("a saved network out of reach is listed", !!flat && flat.visible && flat.description === "Not in reach", flat?.description);
            const sw = t.all(flat, o => o.checked !== undefined && o.toggled !== undefined, [])[0];
            t.check("its switch shows it doesn't join by itself", !!sw && !sw.checked);
            sw.toggled(true);
            const bin = t.all(flat, o => o.text === "Forget", [])[0];
            bin.clicked();
            t.check("forget asks before it forgets", Network.changed.length === 1, JSON.stringify(Network.changed));
            bin.clicked();
            t.check("switch and forget reach NetworkManager", JSON.stringify(Network.changed) === JSON.stringify([["autoJoin", "u-flat", true], ["forget", "u-flat"]]), JSON.stringify(Network.changed));

            // Scanning: the page counts while open, "Scan" scans, "Searching…" meanwhile.
            t.check("the page keeps the scanner on while open", Network.scanUsers === 1 && Network.detailUsers === 1, Network.scanUsers + " " + Network.detailUsers);
            const scanRow = t.all(page, o => o.objectName === "wifiScan", [])[0];
            const scanBtn = t.all(scanRow, o => o.text === "Scan" && o.clicked !== undefined, [])[0];
            t.check("a Scan button", !!scanBtn && scanBtn.visible && scanBtn.enabled);
            t.check("the row counts the networks", scanRow.text === "2 networks", scanRow.text);
            scanBtn.clicked();
            t.check("Scan scans", Network.scans === 1);
            t.check("Searching… while it runs, the button waits", scanRow.text === "Searching…" && !scanBtn.enabled, scanRow.text);
            Network.scanning = false;
            Network.scanFailed = true;
            t.check("a failed scan says so", scanRow.text === "2 networks" && scanBtn.enabled && t.all(page, o => o.kind === "error" && o.text === "The last scan didn't work" && o.visible, []).length === 1);
            Network.scanFailed = false;

            // The cable: no card without a wired device; with one its switch and details.
            const wiredCard = t.all(page, o => o.title === "Wired" && o.collapsible !== undefined, [])[0];
            t.check("no Wired card without a wired device", !!wiredCard && !wiredCard.visible);
            Network.wiredDevices = [{}];
            Network.wired = [{ device: "enp3s0", state: 100, connection: "Office", speed: 1000, ip: {} }];
            Network.wiredDetails = [{ label: "IP address", value: "10.0.0.5" }];
            t.check("a Wired card with a wired device", wiredCard.visible);
            const cable = t.all(wiredCard, o => o.objectName === "wired:enp3s0", [])[0];
            t.check("the cable's switch is on and names its speed", !!cable && cable.checked && cable.text === "Cable" && cable.description === "Connected · 1 Gbit/s", cable?.description);
            const addr = t.all(wiredCard, o => o.objectName === "wiredDetail:IP address", [])[0];
            t.check("the cable's address shows", !!addr && t.all(addr, o => o.text === "10.0.0.5", []).length === 1);
            cable.edited(false);
            t.check("the switch turns the cable off", JSON.stringify(Network.wiredSent) === JSON.stringify([["enp3s0", false]]), JSON.stringify(Network.wiredSent));
            Network.wired = [{ device: "enx1", state: 20, connection: "", speed: 0, ip: {} }];
            Network.wiredDetails = [];
            const unplugged = t.all(wiredCard, o => o.objectName === "wired:enx1", [])[0];
            t.check("a dock's adapter without a cable: off, can't be turned on", !!unplugged && !unplugged.checked && !unplugged.enabled && unplugged.description === "No cable", unplugged?.description);
            Network.wiredDevices = [];
            Network.wired = [];
            t.check("no Wired card once the adapter is gone", !wiredCard.visible);

            // The connected network: its details, sharing it as a QR code.
            const conn = t.all(page, o => o.title === "Connection" && o.collapsible !== undefined, [])[0];
            t.check("no Connection card while not connected", !!conn && !conn.visible);
            Network.wifiDetails = [{ label: "Signal", value: "56%" }, { label: "Band", value: "5 GHz · channel 36" }, { label: "IP address", value: "192.0.2.23" }, { label: "Gateway", value: "192.0.2.1" }, { label: "DNS", value: "192.0.2.3" }];
            Network.wifiConnected = true;
            Network.ssid = "Home";
            t.check("Connection card while connected", conn.visible);
            const det = l => t.all(conn, o => o.objectName === "wifiDetail:" + l, [])[0];
            t.check("signal, band, IP, gateway and DNS rows", ["Signal", "Band", "IP address", "Gateway", "DNS"].every(l => !!det(l) && det(l).visible), conn.children.length);
            t.check("a row shows its value", t.all(det("Band"), o => o.text === "5 GHz · channel 36", []).length === 1);
            const share = t.all(conn, o => o.objectName === "wifiShare", [])[0];
            const showBtn = t.all(share, o => o.text === "Show code" && o.clicked !== undefined, [])[0];
            t.check("Show code offered, nothing read yet", !!showBtn && Network.shareReads === 0 && !page.sharing);
            showBtn.clicked();
            t.check("Show code reads the password", page.sharing && Network.shareReads === 1 && share.description === "Reading the password…", share.description);
            const code = t.all(share, o => o.matrix !== undefined && o.password !== undefined, [])[0];
            t.check("no code before it is read", !!code && !code.visible);
            Network.shareBusy = false;
            Network.shareText = "WIFI:T:WPA;S:Home;P:correct horse;;";
            Network.sharePassword = "correct horse";
            t.check("the code and the password show", code.visible && code.text === Network.shareText && t.all(code, o => o.objectName === "wifiPassword" && o.visible && o.text === "correct horse", []).length === 1);
            t.check("Hide offered", showBtn.text === "Hide");
            showBtn.clicked();
            t.check("Hide forgets the password", !page.sharing && Network.sharePassword === "" && Network.shareText === "" && !code.visible);
            showBtn.clicked();
            Network.shareBusy = false;
            Network.shareError = "Enterprise networks can't be shared";
            t.check("why it can't be shared, no code", t.all(page, o => o.kind === "error" && o.text === "Enterprise networks can't be shared" && o.visible, []).length === 1 && !code.visible);
            Network.ssid = "Office";
            t.check("closes when the network changes", !page.sharing);
            Network.wifiConnected = false;
            t.check("no Connection card after leaving", !conn.visible);

            // A picture of the enterprise row with a name and a password typed (DRIFT_SHOT).
            if (shot.folder !== "") {
                page.join(Network.edu);
                const s = forms.find(x => x.visible);
                const si = t.inputs(s);
                si[1].text = "alice@uni.example";
                si[2].text = "secret";
                si[1].forceActiveFocus();
                shot.take(page, "wifi-join");
            }
        }

        // The captive portal notice against a fake connectivity state: one notification per
        // network while it stays behind its portal; a click on it opens the page.
        QtObject {
            id: fakeNet
            property bool portal: false
            property string portalName: "the network"
            property var portalCommand: ["xdg-open", "http://check.example/"]
        }
        Wifi.PortalNotice {
            id: notice
            source: fakeNet
            property var opened: []
            // Stands in for notify-send: prints the action as if the notification was clicked.
            command: m => ["sh", "-c", "echo default"]
            open: cmd => opened = opened.concat([cmd])
        }
        function portal() {
            t.check("nothing sent without a portal", notice.sent.length === 0);
            fakeNet.portalName = "Hotel Guest";
            fakeNet.portal = true;
            t.check("one notification behind a portal", JSON.stringify(notice.sent) === JSON.stringify(["Hotel Guest"]), JSON.stringify(notice.sent));
            fakeNet.portal = false;
            fakeNet.portal = true;
            fakeNet.portal = false;
            fakeNet.portalName = "WIFIonICE";
            fakeNet.portal = true;
            fakeNet.portalName = "Hotel Guest";
            t.check("again after leaving the portal, and for another network", JSON.stringify(notice.sent) === JSON.stringify(["Hotel Guest", "Hotel Guest", "WIFIonICE", "Hotel Guest"]), JSON.stringify(notice.sent));
            const before = notice.sent.length;
            fakeNet.portalCommand = ["xdg-open", "http://other.example/"];
            t.check("no second one while it stays behind the portal", notice.sent.length === before);
        }
    }
}
