pragma Singleton
import QtQuick
import Quickshell

// A stand-in for kit/services/Network.qml (no NetworkManager): two networks nobody joined yet,
// an enterprise one and a WPA personal one, and two saved ones, one out of reach; what a row
// sends lands in `sent`, what the saved list changes in `changed`. Every other name is the real
// service's: `drift test` fails on one kit/services/Network.qml does not have.
// Stand-in only: edu, home, attic, sent, changed, wiredSent, countModules, scanUsers, scans, detailUsers, shareReads, finishHidden
Singleton {
    property bool available: true
    property bool wifiEnabled: true
    property bool wifiHardwareEnabled: true
    property var wifiDevice: ({})
    property bool wifiConnected: false
    property string ssid: ""
    property var vpnProfiles: []
    property var vpnActive: []
    property bool vpnFailed: false
    property string vpnTried: ""
    property bool vpnBusy: false
    property var sent: []
    property QtObject edu: Net {
        name: "eduroam"
        lock: "eap"
    }
    property QtObject home: Net {
        name: "Home"
        lock: "psk"
    }
    property QtObject attic: Net {
        name: "Attic"
        lock: "psk"
        signalStrength: 0.3
    }
    // The real order keeper (kit/services/NetworkOrder.qml) over the stand-in's networks.
    property var wifiNetworks: [edu, home]
    readonly property NetworkOrder networkOrder: NetworkOrder {
        id: networkOrder
        networks: wifiNetworks
    }
    readonly property var sortedNetworks: networkOrder.list
    property alias orderHolds: networkOrder.holds
    property var savedNetworks: [{
            name: "Office",
            uuid: "u-office",
            ssid: "Office",
            autoJoin: true,
            connected: false,
            inReach: true
        }, {
            name: "Holiday flat",
            uuid: "u-flat",
            ssid: "Holiday flat",
            autoJoin: false,
            connected: false,
            inReach: false
        }]
    property var changed: []
    property bool addBusy: false
    property bool addHidden: false
    property int addExit: 0
    property string hiddenStatus: ""
    property bool portal: false
    property string portalName: "the network"
    // A cable (the test fills them in): devices, the parsed list, detail rows, the switches sent.
    property var wiredDevices: []
    property bool ethernetConnected: false
    property var wired: []
    property var wiredDetails: []
    property var wiredSent: []
    function setWired(device, on) {
        wiredSent = wiredSent.concat([[device, on]]);
    }
    property var portalCommand: ["xdg-open", "http://connectivity-check.example/"]

    component Net: QtObject {
        property string name
        property string lock
        property bool connected: false
        property bool known: false
        property bool stateChanging: false
        property real signalStrength: 0.6
    }

    // A page holds "scan" and "details" through its ServiceRef while it shows.
    function addRef(modules) {
        countModules(modules, 1);
    }
    function removeRef(modules) {
        countModules(modules, -1);
    }
    function countModules(modules, by) {
        for (const m of modules ?? []) {
            if (m === "scan")
                scanUsers += by;
            else if (m === "details")
                detailUsers += by;
        }
    }
    function vpnLine(p) {
        return p.type;
    }
    function networkStatus(n) {
        return n.lock;
    }
    function join(n) {
        return n.lock;
    }
    function submitJoin(n, kind, values) {
        sent = sent.concat([{
                ssid: n.name,
                kind: kind,
                values: values
            }]);
        return true;
    }
    function savedLine(p) {
        return p.inReach ? "In reach" : "Not in reach";
    }
    function forgetSaved(uuid) {
        changed = changed.concat([["forget", uuid]]);
    }
    function setAutoJoin(uuid, on) {
        changed = changed.concat([["autoJoin", uuid, on]]);
    }
    // Joining a hidden network: busy, then done (the test sets addExit first to fail it).
    function joinHidden(o) {
        sent = sent.concat([{
                ssid: o.ssid,
                kind: "hidden",
                values: o
            }]);
        addHidden = true;
        addBusy = true;
        hiddenStatus = "Joining " + o.ssid + " …";
        return true;
    }
    function finishHidden(exitCode, line) {
        addExit = exitCode;
        hiddenStatus = line;
        addBusy = false;
    }
    // Scanning: the page counts as a user while it shows; scan() is "Scan".
    property int scanUsers: 0
    property int scans: 0
    property bool scanning: false
    property bool scanFailed: false
    function scan() {
        scans++;
        scanning = true;
        return true;
    }
    // The connected network's details and sharing it (the test fills them in).
    property int detailUsers: 0
    property var wifiDetails: []
    property bool shareBusy: false
    property string shareText: ""
    property string sharePassword: ""
    property string shareError: ""
    property int shareReads: 0
    function readShare() {
        shareReads++;
        shareBusy = true;
        return true;
    }
    function forgetShare() {
        shareBusy = false;
        shareText = "";
        sharePassword = "";
        shareError = "";
    }
    function setWifiEnabled(on) {
    }
}
