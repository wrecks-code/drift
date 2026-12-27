pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import "network.js" as N
import "../qs"

// Wi-Fi, cable and VPN state. Devices, Wi-Fi networks and connecting come from Quickshell's
// NetworkManager module; VPNs aren't in it, so one long-running `nmcli monitor` triggers a
// re-read of the active connections, and VPNs go up and down through `nmcli connection`.
// Module "secrets" (`ServiceRef { service: Network; modules: ["secrets"] }`, the Drift bar only):
// drift-nm-agent registers as NetworkManager's secret agent; what it asks for is `secretAsk`, the
// prompt answers with answerSecret() or cancelSecret(). A VPN's sign-in runs there too (its own
// window, or the prompt): `vpnSigningIn` while it is open.
// Module "scan": Wi-Fi scanning while a page shows the networks; module "details": the connected
// network's details and the wired devices while a page shows them (`modules: ["scan", "details"];
// active: page.visible`).
// A reference without `modules` holds neither. Every nmcli whose text is read runs with LC_ALL=C:
// its errors are matched in English (network.js).
// A captive portal (hotel, train): `portal`, `portalName`, `portalCommand` opens its page.
RefCounted {
    id: root

    moduleRefs: ({ secrets: 0, scan: 0, details: 0 })
    readonly property bool agentWanted: active && moduleRefs.secrets > 0 && available
    // Registered with NetworkManager.
    readonly property bool agentReady: agent.ready
    // What NetworkManager waits for, oldest first ({ id, kind, retry, uuid, …}: Wi-Fi asks carry
    // ssid and identity, VPN asks (kind "vpn") name, line and fields).
    readonly property var secretAsks: agent.asks
    readonly property var secretAsk: agent.ask

    function answerSecret(id, secrets) {
        agent.answer(id, {
            secrets: secrets
        });
    }
    function cancelSecret(id) {
        agent.cancel(id);
    }

    readonly property bool available: active && Networking.backend === NetworkBackendType.NetworkManager
    readonly property var devices: active ? Networking.devices.values : []
    readonly property var wifiDevice: devices.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property var wiredDevices: devices.filter(d => d.type === DeviceType.Wired)

    readonly property bool wifiEnabled: active && Networking.wifiEnabled
    readonly property bool wifiHardwareEnabled: active && Networking.wifiHardwareEnabled
    readonly property var wifiNetworks: wifiDevice ? wifiDevice.networks.values : []
    readonly property var wifiNetwork: wifiNetworks.find(n => n.connected) ?? null
    // The networks to offer: the connected one, then saved ones, then by signal; the same array
    // until that order changes, and held while a join form is open (`orderHolds`, NetworkOrder).
    readonly property NetworkOrder networkOrder: NetworkOrder {
        id: networkOrder
        networks: root.wifiNetworks
    }
    readonly property var sortedNetworks: networkOrder.list
    property alias orderHolds: networkOrder.holds
    readonly property bool wifiConnected: !!wifiDevice && wifiDevice.connected && !!wifiNetwork
    readonly property bool wifiConnecting: !!wifiDevice && wifiDevice.state === ConnectionState.Connecting
    readonly property string ssid: wifiNetwork?.name ?? ""
    readonly property int signalPercent: N.percent(wifiNetwork?.signalStrength ?? 0)
    readonly property int wifiBars: N.wifiBars(signalPercent)
    readonly property bool ethernetConnected: wiredDevices.some(d => d.connected)

    // Captive portal: NetworkManager's connectivity check found a sign-in page between this
    // machine and the internet. Never while the check is off or has no address to check (then
    // NetworkManager can't tell, and Drift shows nothing).
    readonly property bool portalCheck: available && Networking.canCheckConnectivity && Networking.connectivityCheckEnabled
    readonly property bool portal: portalCheck && Networking.connectivity === NetworkConnectivity.Portal
    readonly property string portalName: N.portalName(ssid)
    // NetworkManager's check address (read when a portal shows up); opening it lands on the
    // portal's page in the default browser.
    property string checkUri: ""
    readonly property var portalCommand: ["xdg-open", N.portalUrl(checkUri)]
    onPortalChanged: if (portal && !checkUriCmd.running)
        checkUriCmd.running = true

    // "ethernet" | "wifi" | "connecting" | "disconnected" (VPN is separate: vpnConnected).
    readonly property string kind: N.kind({
        wiredConnected: ethernetConnected,
        wifiConnected: wifiConnected,
        wifiConnecting: wifiConnecting
    })
    readonly property string wifiIconName: N.wifiIconName(wifiConnected, wifiConnecting, signalPercent)

    // VPN profiles ({ name, uuid, type }) and the ones that are up.
    property var vpnProfiles: []
    property var vpnActive: []
    readonly property bool vpnAvailable: available
    readonly property bool vpnConnected: vpnActive.length > 0
    property bool vpnBusy: false
    // The profile last asked to connect, and whether that failed.
    property string vpnTried: ""
    property bool vpnFailed: false
    // The profile whose sign-in is open (drift-nm-agent: the VPN's own window or the prompt), and
    // how the last one ended when it didn't work ("canceled", "timeout", "failed", "stopped").
    property string vpnSigningIn: ""
    property string vpnEnded: ""
    property string vpnStderr: ""
    // Why the last try failed, in plain words ("" while it didn't).
    readonly property string vpnError: vpnFailed ? N.vpnFailLine(vpnEnded, vpnStderr) : ""
    // The profile a switch is about: the one that is up, else the last tried, else the first.
    readonly property var vpnTarget: vpnActive[0] ?? vpnProfiles.find(p => p.uuid === vpnTried) ?? vpnProfiles[0] ?? null
    readonly property string vpnStatus: N.vpnStatus(vpnConnected, vpnBusy, vpnFailed, vpnTarget?.name ?? "", vpnSigningIn !== "" && vpnSigningIn === vpnTarget?.uuid, vpnError)
    // A VPN row's line in a list: signing in, why it failed, else its type.
    function vpnLine(p) {
        if (vpnSigningIn !== "" && vpnSigningIn === p.uuid)
            return "Signing in…";
        if (vpnFailed && vpnTried === p.uuid)
            return vpnError;
        return p.type;
    }

    function connectVpn(uuid) {
        vpnTried = uuid;
        vpnFailed = false;
        vpnEnded = "";
        vpnStderr = "";
        // Long enough for a sign-in: NetworkManager waits 120 s for it (nmcli's own default is 90).
        vpnCmd.exec(["nmcli", "--wait", "180", "connection", "up", "uuid", uuid]);
    }
    function disconnectVpn(uuid) {
        vpnFailed = false;
        vpnCmd.exec(["nmcli", "connection", "down", "uuid", uuid || (vpnActive[0]?.uuid ?? "")]);
    }
    // drift-nm-agent's word on a VPN's sign-in ({ uuid, name, state, via }).
    function vpnSignIn(v) {
        if (v.state === "signing-in") {
            vpnSigningIn = v.uuid;
            vpnEnded = "";
            return;
        }
        if (vpnSigningIn === v.uuid)
            vpnSigningIn = "";
        if (v.state !== "done")
            vpnEnded = v.state;
    }
    // A network's key management, as NetworkManager reports it: "open" (open, OWE), "psk"
    // (WPA/WPA2 personal, WPA3 SAE), "eap" (WPA/WPA2/WPA3 Enterprise) or "other" (WEP, LEAP,
    // WPA3 192-bit, unknown).
    function keyMgmt(n) {
        switch (n?.security) {
        case WifiSecurityType.Open:
        case WifiSecurityType.Owe:
            return "open";
        case WifiSecurityType.WpaPsk:
        case WifiSecurityType.Wpa2Psk:
        case WifiSecurityType.Sae:
            return "psk";
        case WifiSecurityType.WpaEap:
        case WifiSecurityType.Wpa2Eap:
            return "eap";
        }
        return "other";
    }
    // A network's security in words ("WPA2 Personal"), "" when unknown.
    function securityName(n) {
        switch (n?.security) {
        case WifiSecurityType.Open:
            return "Open";
        case WifiSecurityType.Owe:
            return "Open, encrypted (OWE)";
        case WifiSecurityType.WpaPsk:
            return "WPA Personal";
        case WifiSecurityType.Wpa2Psk:
            return "WPA2 Personal";
        case WifiSecurityType.Sae:
            return "WPA3 Personal";
        case WifiSecurityType.WpaEap:
            return "WPA Enterprise";
        case WifiSecurityType.Wpa2Eap:
            return "WPA2 Enterprise";
        case WifiSecurityType.Wpa3SuiteB192:
            return "WPA3 Enterprise (192-bit)";
        case WifiSecurityType.StaticWep:
        case WifiSecurityType.DynamicWep:
            return "WEP";
        case WifiSecurityType.Leap:
            return "LEAP";
        }
        return "";
    }
    // A network's line under its name: "Connecting…", "Connected", "Wrong password?", "Saved", …
    function networkStatus(n) {
        if (n.stateChanging || (addBusy && !addHidden && addSsid === n.name))
            return "Connecting…";
        if (n.connected)
            return "Connected";
        if (addError && !addHidden && addSsid === n.name)
            return addError;
        if (n.connectionFailed && n.reason === ConnectionFailReason.NoSecrets)
            return "Wrong password?";
        return n.known ? "Saved" : N.lockLabel(keyMgmt(n));
    }
    // Saved, open and other networks join at once (NetworkManager asks through the prompt if it
    // needs something). A new WPA personal or Enterprise one returns what its row has to ask:
    // "psk" (a password, then connectWithPsk) or "eap" (user name and password, then joinEnterprise).
    function join(n) {
        const k = keyMgmt(n);
        if (n.known || (k !== "psk" && k !== "eap")) {
            n.connect();
            return "";
        }
        return k;
    }

    // Sends what a new network's row asked ("psk": values.password; "eap": see joinEnterprise).
    function submitJoin(n, kind, values) {
        if (kind === "eap")
            return joinEnterprise(n, values);
        if (kind !== "psk" || !N.joinReady("psk", values))
            return false;
        n.connectWithPsk(values.password);
        return true;
    }

    // Adding a profile through nmcli (a new WPA-Enterprise network, or one that doesn't show its
    // name): the network being joined, whether it is the hidden kind, whether nmcli still runs, and
    // its error when it failed.
    property string addSsid: ""
    property bool addHidden: false
    property string addSecurity: ""
    property bool addBusy: false
    property int addExit: 0
    property string addStderr: ""
    readonly property string addError: addBusy || addExit === 0 ? "" : addHidden ? N.hiddenFailLine(addSecurity, addStderr) : N.eapFailLine(addStderr)
    // What goes to nmcli's stdin once it runs (the passwd-file), then forgotten.
    property string addSecret: ""
    function addProfile(ssid, hidden, security, command, secret) {
        addSsid = ssid;
        addHidden = hidden;
        addSecurity = security;
        addExit = 0;
        addStderr = "";
        addSecret = secret;
        addCmd.stdinEnabled = true;
        addCmd.exec(command);
    }
    // Creates the profile (PEAP or TTLS with MSCHAPv2; o: { identity, password, method, domain,
    // ca, caCert }, see network.js eapProfileArgs) and brings it up.
    function joinEnterprise(n, o) {
        if (!n || addBusy || keyMgmt(n) !== "eap" || !N.joinReady("eap", o))
            return false;
        addProfile(n.name, false, "eap", N.eapCommand(Object.assign({}, o, {
            ssid: n.name
        })), N.eapSecretFile(o.password));
        return true;
    }
    // "Join another network": one that doesn't show its name (o: { ssid, security: "open" | "psk"
    // | "eap", password, … }, see network.js hiddenCommand). Its line: hiddenStatus.
    function joinHidden(o) {
        if (addBusy || !N.hiddenReady(o))
            return false;
        addProfile(String(o.ssid).trim(), true, o.security, N.hiddenCommand(o), N.hiddenSecretFile(o));
        return true;
    }
    readonly property string hiddenStatus: !addHidden ? "" : addBusy ? "Joining " + addSsid + " …" : addError

    // Saved Wi-Fi networks, in reach or not ({ name, uuid, ssid, autoJoin, connected, inReach },
    // network.js savedNetworks), from NetworkManager's profiles.
    property var wifiProfiles: []
    property var profileSsids: ({})
    readonly property var savedNetworks: N.savedNetworks(wifiProfiles, profileSsids, wifiNetworks.map(n => n.name))
    function savedLine(p) {
        return N.savedLine(p, wifiEnabled);
    }
    function forgetSaved(uuid) {
        profileCmd.run(["nmcli", "connection", "delete", "uuid", uuid]);
    }
    function setAutoJoin(uuid, on) {
        profileCmd.run(["nmcli", "connection", "modify", "uuid", uuid, "connection.autoconnect", on ? "yes" : "no"]);
    }

    // While a reference holds the "scan" module, keep scanning. It scans at once, and again once
    // the adapter shows up or Wi-Fi is switched on meanwhile. scan(): a scan now ("Scan"),
    // `scanning` until it ended.
    readonly property bool scanning: scanner.scanning
    readonly property bool scanFailed: scanner.failed
    function scan() {
        return scanner.scan();
    }
    function setWifiEnabled(on) {
        Networking.wifiEnabled = on;
    }
    WifiScan {
        id: scanner
        device: root.wifiDevice
        wifiEnabled: root.wifiEnabled
        users: root.active ? root.moduleRefs.scan : 0
    }

    // The connected network's details while a reference holds the "details" module: signal, band and speed, security, addresses,
    // gateway, DNS ({ label, value } rows, network.js wifiDetails). Read again on every change
    // NetworkManager reports.
    readonly property bool detailsWanted: active && moduleRefs.details > 0 && wifiConnected
    property var wifiIp: null
    property var wifiAp: null
    readonly property var wifiDetails: wifiConnected ? N.wifiDetails({
        signal: signalPercent,
        ap: wifiAp,
        ip: wifiIp,
        security: securityName(wifiNetwork)
    }) : []
    onDetailsWantedChanged: readDetails()
    onSsidChanged: readDetails()
    function readDetails() {
        if (!detailsWanted || !wifiDevice) {
            if (!wifiConnected) {
                wifiIp = null;
                wifiAp = null;
            }
            return;
        }
        detailCmd.running = false;
        detailCmd.exec(["nmcli", "-t", "-f", "IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS,IP6.GATEWAY,IP6.DNS", "device", "show", String(wifiDevice.name)]);
        apCmd.running = false;
        apCmd.exec(["nmcli", "-t", "-f", "IN-USE,FREQ,CHAN,RATE", "device", "wifi", "list", "--rescan", "no", "ifname", String(wifiDevice.name)]);
    }
    Process {
        id: detailCmd
        environment: ({
                LC_ALL: "C"
            })
        stdout: StdioCollector {
            onStreamFinished: root.wifiIp = N.parseDeviceShow(text)
        }
    }
    // The wired devices ({ device, state, connection, speed, ip }: network.js parseWired) while a
    // reference holds "details" and there is one; [] otherwise. `wiredDetails` are the connected
    // ones' rows, setWired(device, on) connects or disconnects one (`nmcli device`).
    readonly property bool wiredWanted: active && moduleRefs.details > 0 && wiredDevices.length > 0
    property var wired: []
    readonly property var wiredDetails: N.wiredDetails(wired)
    onWiredWantedChanged: readWired()
    function readWired() {
        if (!wiredWanted) {
            wired = [];
            return;
        }
        wiredCmd.running = false;
        wiredCmd.exec(["nmcli", "-t", "-f", "GENERAL.DEVICE,GENERAL.TYPE,GENERAL.STATE,GENERAL.CONNECTION,CAPABILITIES.SPEED,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS,IP6.GATEWAY,IP6.DNS", "device", "show"]);
    }
    function setWired(device, on) {
        wiredSwitch.exec(["nmcli", "device", on ? "connect" : "disconnect", String(device)]);
    }
    Process {
        id: wiredCmd
        environment: ({
                LC_ALL: "C"
            })
        stdout: StdioCollector {
            onStreamFinished: root.wired = N.parseWired(text)
        }
    }
    Process {
        id: wiredSwitch
        onExited: root.readWired()
    }
    Process {
        id: apCmd
        environment: ({
                LC_ALL: "C"
            })
        stdout: StdioCollector {
            onStreamFinished: root.wifiAp = N.parseInUse(text)
        }
    }

    // Sharing the connected network (a QR code a phone reads): readShare() reads its saved
    // password from NetworkManager, `shareText` is the QR code's text ("" while not read or not
    // shareable, `shareError` then says why), forgetShare() drops it. The password is only held
    // here while something shows it, never logged or written anywhere.
    readonly property var connectedProfile: savedNetworks.find(p => p.connected) ?? null
    property bool shareBusy: false
    property string shareText: ""
    property string sharePassword: ""
    property string shareError: ""
    function readShare() {
        forgetShare();
        if (!connectedProfile) {
            shareError = "Not a saved network";
            return false;
        }
        shareBusy = true;
        shareCmd.exec(["nmcli", "-s", "-t", "-f", "802-11-wireless.ssid,802-11-wireless.hidden,802-11-wireless-security.key-mgmt,802-11-wireless-security.psk", "connection", "show", "uuid", connectedProfile.uuid]);
        return true;
    }
    function forgetShare() {
        shareCmd.running = false;
        shareBusy = false;
        shareText = "";
        sharePassword = "";
        shareError = "";
    }
    onWifiConnectedChanged: if (!wifiConnected)
        forgetShare()
    Process {
        id: shareCmd
        environment: ({
                LC_ALL: "C"
            })
        property string out: ""
        stdout: StdioCollector {
            onStreamFinished: shareCmd.out = text
        }
        onExited: exitCode => {
            const share = N.parseShare(out);
            out = "";
            root.shareBusy = false;
            root.shareError = N.shareFailLine(share, exitCode);
            root.shareText = root.shareError === "" ? N.wifiQrText(share) : "";
            root.sharePassword = root.shareError === "" ? share.password : "";
        }
    }

    AgentProcess {
        id: agent
        wanted: root.agentWanted
        // An absolute path, as the units and the session find Drift's tools.
        command: [Paths.tool("drift-nm-agent")]
        onMessage: m => {
            if (m.vpn)
                root.vpnSignIn(m.vpn);
            else if (m.error)
                console.warn("drift-nm-agent: " + m.error);
        }
        onStopped: root.vpnSigningIn = ""
    }

    Process {
        id: addCmd
        environment: ({
                LC_ALL: "C"
            })
        onStarted: {
            write(root.addSecret);
            root.addSecret = "";
            stdinEnabled = false;
        }
        onRunningChanged: root.addBusy = running
        stderr: StdioCollector {
            onStreamFinished: root.addStderr = text
        }
        onExited: exitCode => {
            root.addSecret = "";
            root.addExit = exitCode;
        }
    }

    // Forgetting a saved network, switching its auto-join; one after the other.
    Process {
        id: profileCmd
        property var waiting: []
        function run(cmd) {
            if (running) {
                waiting = waiting.concat([cmd]);
                return;
            }
            exec(cmd);
        }
        onExited: {
            if (waiting.length) {
                const next = waiting[0];
                waiting = waiting.slice(1);
                exec(next);
            }
            reread.restart();
        }
    }

    Process {
        id: checkUriCmd
        command: ["busctl", "get-property", "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager", "org.freedesktop.NetworkManager", "ConnectivityCheckUri"]
        stdout: StdioCollector {
            onStreamFinished: root.checkUri = N.busString(text)
        }
    }
    // Behind a portal, check again now and then, so the row and the state go once signed in
    // (NetworkManager's own interval is minutes).
    Timer {
        running: root.portal
        repeat: true
        interval: 15000
        onTriggered: Networking.checkConnectivity()
    }

    Process {
        id: vpnCmd
        environment: ({
                LC_ALL: "C"
            })
        onRunningChanged: root.vpnBusy = running
        stderr: StdioCollector {
            onStreamFinished: root.vpnStderr = text
        }
        onExited: exitCode => {
            root.vpnFailed = exitCode !== 0 && command.includes("up");
            root.vpnSigningIn = "";
            reread.restart();
        }
    }

    // NetworkManager prints a line on every change; re-read the connections shortly after (and
    // after the monitor came back: NetworkManager restarted).
    Watch {
        wanted: root.active
        command: ["nmcli", "-t", "monitor"]
        stdout: SplitParser {
            onRead: reread.restart()
        }
        onRunningChanged: if (running)
            reread.restart()
    }
    Timer {
        id: reread
        interval: 250
        onTriggered: {
            conns.running = false;
            conns.running = true;
            root.readDetails();
            root.readWired();
        }
    }
    Process {
        id: conns
        environment: ({
                LC_ALL: "C"
            })
        command: ["nmcli", "-t", "-f", "NAME,UUID,TYPE,DEVICE,STATE,AUTOCONNECT", "connection", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                const conns = N.parseConnections(text);
                root.wifiProfiles = N.wifiProfiles(conns);
                // A profile's name can differ from its network's name: read those not known yet.
                const unread = root.wifiProfiles.filter(p => root.profileSsids[p.uuid] === undefined);
                if (unread.length && !ssids.running) {
                    ssids.asked = unread.map(p => p.uuid);
                    ssids.exec(["nmcli", "-t", "-f", "connection.uuid,802-11-wireless.ssid", "connection", "show"].concat(...unread.map(p => ["uuid", p.uuid])));
                }
                const all = N.vpns(conns);
                root.vpnProfiles = all.map(c => ({
                            name: c.name,
                            uuid: c.uuid,
                            type: c.type
                        }));
                root.vpnActive = N.activeVpns(all);
                if (root.vpnActive.length)
                    root.vpnFailed = false;
            }
        }
    }
    Process {
        id: ssids
        environment: ({
                LC_ALL: "C"
            })
        // Asked and not answered (gone meanwhile): null, so it goes by its name and isn't asked again.
        property var asked: []
        stdout: StdioCollector {
            onStreamFinished: {
                const read = Object.assign({}, root.profileSsids);
                for (const u of ssids.asked)
                    read[u] = null;
                root.profileSsids = Object.assign(read, N.parseSsids(text));
            }
        }
    }
}
