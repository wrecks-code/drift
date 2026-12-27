.pragma library

// nmcli -t prints fields separated by ":" and escapes ":" and "\" inside values with "\".
function splitTerse(line) {
    const out = [];
    let cur = "";
    for (let i = 0; i < line.length; i++) {
        const c = line[i];
        if (c === "\\" && i + 1 < line.length) {
            cur += line[++i];
        } else if (c === ":") {
            out.push(cur);
            cur = "";
        } else {
            cur += c;
        }
    }
    out.push(cur);
    return out;
}

// `nmcli -t -f NAME,UUID,TYPE,DEVICE,STATE,AUTOCONNECT connection show [--active]`
function parseConnections(text) {
    const out = [];
    for (const line of String(text || "").split("\n")) {
        if (!line.trim())
            continue;
        const f = splitTerse(line);
        out.push({ name: f[0] || "", uuid: f[1] || "", type: f[2] || "", device: f[3] || "", state: f[4] || "", autoconnect: f[5] !== "no" });
    }
    return out;
}

// The saved Wi-Fi profiles among the connections.
function wifiProfiles(conns) {
    return (conns || []).filter(c => c.type === "802-11-wireless");
}

// `nmcli -t -f connection.uuid,802-11-wireless.ssid connection show uuid A uuid B …`: one
// "field:value" line each, a block per profile. Returns { uuid: ssid }.
function parseSsids(text) {
    const out = {};
    let uuid = "";
    for (const line of String(text || "").split("\n")) {
        const f = splitTerse(line);
        const value = f.slice(1).join(":");
        if (f[0] === "connection.uuid")
            uuid = value;
        else if (f[0] === "802-11-wireless.ssid" && uuid)
            out[uuid] = value;
    }
    return out;
}

// The saved networks, the connected one first, then those in reach, then by name:
// { name, uuid, ssid, autoJoin, connected, inReach }. ssids: { uuid: ssid } (parseSsids; a
// profile not read yet goes by its name), inReach: the names of the networks scanned now.
function savedNetworks(profiles, ssids, inReach) {
    const near = new Set(inReach || []);
    return (profiles || []).map(p => {
        const ssid = (ssids || {})[p.uuid] ?? p.name;
        return { name: p.name, uuid: p.uuid, ssid: ssid, autoJoin: p.autoconnect !== false, connected: p.state === "activated", inReach: near.has(ssid) };
    }).sort((a, b) => (b.connected - a.connected) || (b.inReach - a.inReach) || a.name.localeCompare(b.name));
}

// A saved network's line: "Connected", "In reach", "Not in reach" ("" while Wi-Fi is off: then
// nothing is in reach), and when it doesn't join by itself, so.
function savedLine(p, wifiOn) {
    const where = p.connected ? "Connected" : !wifiOn ? "" : p.inReach ? "In reach" : "Not in reach";
    if (p.autoJoin)
        return where;
    return where ? where + " · joins only when you click it" : "Joins only when you click it";
}

// NetworkManager calls its VPNs "vpn" (OpenVPN, … plugins) or "wireguard".
function isVpn(c) {
    return c.type === "vpn" || c.type === "wireguard";
}

function vpns(conns) {
    return (conns || []).filter(isVpn);
}

// The VPNs that are up (an activating one is not up yet).
function activeVpns(conns) {
    return vpns(conns).filter(c => c.state === "activated");
}

// The VPN tile's line: the state, then the profile it is about. While its sign-in (the VPN's own
// window or Drift's prompt) is open, "Signing in…"; a failure says what went wrong (vpnFailLine).
function vpnStatus(up, busy, failed, name, signingIn, failLine) {
    const state = signingIn ? "Signing in…" : busy ? (up ? "Disconnecting…" : "Connecting…") : up ? "On" : failed ? (failLine || "Failed") : "Off";
    return name ? state + " · " + name : state;
}

// Why a VPN didn't come up, in plain words: how drift-nm-agent says its sign-in ended
// ("canceled", "timeout", "failed", "stopped"), else nmcli's error.
function vpnFailLine(ended, stderr) {
    switch (ended) {
    case "canceled":
        return "Sign-in cancelled";
    case "timeout":
        return "Sign-in timed out";
    case "failed":
        return "Sign-in failed";
    }
    const e = String(stderr || "");
    if (/secrets were required/i.test(e))
        return "Needs a sign-in";
    if (/timeout|timed out|in time/i.test(e))
        return "Timed out";
    return "Failed to connect";
}

// What the network icon shows: a cable wins over Wi-Fi.
function kind(s) {
    if (s.wiredConnected)
        return "ethernet";
    if (s.wifiConnecting)
        return "connecting";
    return s.wifiConnected ? "wifi" : "disconnected";
}

// A signal strength as 0..100, from 0..1 (Quickshell) or 0..100 (nmcli).
function percent(strength) {
    const s = Number(strength) || 0;
    return Math.round(s <= 1 ? s * 100 : s);
}

// How many signal bars a strength fills.
function wifiBars(percentValue) {
    return percentValue >= 50 ? 3 : (percentValue >= 25 ? 2 : 1);
}

function wifiIconName(connected, connecting, percentValue) {
    if (connecting)
        return "wifi";
    if (!connected)
        return "wifi_off";
    return ["", "wifi_1_bar", "wifi_2_bar", "wifi"][wifiBars(percentValue)];
}

// The fields a prompt shows for an ask: { key, label, secret, value }.
function secretFields(ask) {
    switch (ask?.kind) {
    case "psk":
        return [{ key: "psk", label: "Password", secret: true, value: "" }];
    case "wep":
        return [{ key: "wep-key0", label: "Key", secret: true, value: "" }];
    case "eap":
        return [{ key: "identity", label: "User name", secret: false, value: ask.identity || "" }, { key: "password", label: "Password", secret: true, value: "" }];
    case "key":
        return [{ key: "private-key-password", label: "Certificate password", secret: true, value: "" }];
    case "vpn":
        // What the VPN plugin's dialog or NetworkManager's hints named, with their labels.
        return (ask.fields || []).map(f => ({ key: f.key, label: f.label || "Password", secret: f.secret !== false, value: f.value || "" }));
    }
    return [];
}

// Whether the values ({ key: text }) can go to NetworkManager: WPA personal takes 8–63
// characters or 64 hex digits, WEP 5 or 13 characters or 10 or 26 hex digits, the rest anything
// but empty.
function secretValid(ask, values) {
    const v = values || {};
    switch (ask?.kind) {
    case "psk": {
        const p = v.psk || "";
        return (p.length >= 8 && p.length <= 63) || /^[0-9a-fA-F]{64}$/.test(p);
    }
    case "wep": {
        const k = v["wep-key0"] || "";
        return k.length === 5 || k.length === 13 || /^([0-9a-fA-F]{10}|[0-9a-fA-F]{26})$/.test(k);
    }
    case "eap":
        return !!v.identity && !!v.password;
    case "key":
        return !!v["private-key-password"];
    case "vpn": {
        const fields = ask.fields || [];
        return fields.length > 0 && fields.every(f => !!v[f.key]);
    }
    }
    return false;
}

// The prompt's heading and the line under it.
function secretTitle(ask) {
    if (ask?.kind === "vpn")
        return "Sign in to " + (ask.name || "the VPN");
    return ask?.kind === "eap" ? "Sign in to " + ask.ssid : (ask?.ssid || "Wi-Fi") + " needs a password";
}
function secretLine(ask) {
    if (ask?.kind === "vpn") {
        // The server's own words (a one-time code's prompt) come first.
        if (ask.line)
            return ask.line;
        return ask.retry ? "That didn't work. Check what you entered and try again." : "This VPN asks for this before it connects.";
    }
    if (ask?.retry)
        return "That didn't work. Check the password and try again.";
    if (ask?.kind === "eap")
        return "This network asks for your user name and password.";
    if (ask?.kind === "key")
        return "This network signs in with a certificate; its key is locked with a password.";
    return "Enter the password to join it.";
}

// What a network's row asks before joining a new one, by its key management ("psk", "eap",
// "open", "other"): the PSK row only for WPA/WPA3 personal, user name and password for
// WPA-Enterprise, nothing for open ones and the rest (WEP, LEAP, WPA3 192-bit: NetworkManager
// asks through the prompt, or Network Connections sets them up).
function joinFields(keyMgmt) {
    switch (keyMgmt) {
    case "psk":
        return ["password"];
    case "eap":
        return ["identity", "password"];
    }
    return [];
}

// The line under a network that is not saved yet.
function lockLabel(keyMgmt) {
    return { psk: "Password", eap: "User name and password", open: "Open" }[keyMgmt] || "Secured";
}

// A join row's values, as joinReady, Network.submitJoin and eapProfileArgs take them.
function joinValues(identity, password, method, ca, caCert, domain) {
    return { identity: identity, password: password, method: method, ca: ca, caCert: caCert, domain: domain };
}

// Whether a row's values ({ identity, password, ca: "system" | "file" | "none", caCert }) can join.
function joinReady(keyMgmt, v) {
    const p = v?.password || "";
    if (keyMgmt === "psk")
        return (p.length >= 8 && p.length <= 63) || /^[0-9a-fA-F]{64}$/.test(p);
    if (keyMgmt === "eap")
        return !!(v.identity || "").trim() && p !== "" && (v.ca !== "file" || (v.caCert || "").trim().startsWith("/"));
    return false;
}

// The enterprise row's warning, "" while the server is checked.
function serverCheckLine(ca) {
    return ca === "none" ? "The server is not checked: a fake network with this name could read your password." : "";
}

// The `nmcli connection add` arguments for a WPA-Enterprise network (PEAP or TTLS, inner
// MSCHAPv2), without the password. o: { ssid, identity, method: "peap" | "ttls", domain,
// ca: "system" (the system's CA store, the default) | "file" (caCert, an absolute path) | "none" }.
function eapProfileArgs(o) {
    const args = ["type", "wifi", "con-name", o.ssid, "ssid", o.ssid, "wifi-sec.key-mgmt", "wpa-eap",
        "802-1x.eap", o.method === "ttls" ? "ttls" : "peap", "802-1x.phase2-auth", "mschapv2",
        "802-1x.identity", (o.identity || "").trim()];
    if (o.ca === "file")
        args.push("802-1x.ca-cert", (o.caCert || "").trim());
    else if (o.ca !== "none")
        args.push("802-1x.system-ca-certs", "yes");
    const domain = (o.domain || "").trim();
    if (domain && o.ca !== "none")
        args.push("802-1x.domain-suffix-match", domain);
    return args;
}

// The command that creates the profile and brings it up. The password never goes on a command
// line: nmcli reads it as a passwd-file from stdin (eapSecretFile), answers NetworkManager's
// request with it, and NetworkManager saves it in the profile, as with drift-nm-agent's answers.
// A wrong one ends in the agent's prompt ("That didn't work") or in nmcli's error on stderr.
function eapCommand(o) {
    const script = 'export LC_ALL=C; u=$(nmcli connection add "$@" | grep -oE "[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}") && [ -n "$u" ] && exec nmcli connection up uuid "$u" passwd-file /dev/stdin';
    return ["sh", "-c", script, "sh"].concat(eapProfileArgs(o));
}

// nmcli's passwd-file line for the password (a backslash doubled, no line breaks).
function eapSecretFile(password) {
    return secretLineFor("802-1x.password", password);
}
function secretLineFor(key, password) {
    return key + ":" + String(password || "").replace(/\\/g, "\\\\").replace(/[\r\n]/g, "") + "\n";
}

// The row's line when joining an enterprise network failed, from nmcli's stderr.
function eapFailLine(stderr) {
    const lines = String(stderr || "").split("\n").map(l => l.trim()).filter(l => l.startsWith("Error:"));
    const last = (lines[lines.length - 1] || "").replace(/^Error:\s*/, "").replace(/^Connection activation failed:\s*/, "").replace(/\.$/, "");
    if (/secrets were required|802\.1x supplicant|authentication|timeout|timed out/i.test(last) || !last)
        return "Couldn't sign in. Check the user name, the password and the settings under More.";
    if (/ca-cert|certificate/i.test(last))
        return "Couldn't use the certificate: " + last;
    return "Couldn't join: " + last;
}

// Joining a network that doesn't show its name ("Join another network"). o: { ssid, security:
// "open" | "psk" | "eap", password, and for "eap" what eapProfileArgs takes }.

// Whether the form can join: a name of 1 to 32 bytes, and what its security asks.
function hiddenReady(o) {
    const ssid = String(o?.ssid || "").trim();
    let bytes = 0;
    for (const ch of ssid) {
        const c = ch.codePointAt(0);
        bytes += c < 0x80 ? 1 : c < 0x800 ? 2 : c < 0x10000 ? 3 : 4;
    }
    if (bytes < 1 || bytes > 32)
        return false;
    return o.security === "open" || joinReady(o.security, o);
}

// The `nmcli connection add` arguments: a profile that looks for the network by probing for its
// name (802-11-wireless.hidden), without the password.
function hiddenProfileArgs(o) {
    const ssid = String(o.ssid || "").trim();
    const base = ["type", "wifi", "con-name", ssid, "ssid", ssid, "802-11-wireless.hidden", "yes"];
    if (o.security === "psk")
        return base.concat(["wifi-sec.key-mgmt", "wpa-psk"]);
    if (o.security === "eap")
        return base.concat(eapProfileArgs(Object.assign({}, o, { ssid: ssid })).slice(6));
    return base;
}

// What nmcli reads from stdin as its passwd-file ("" for an open network).
function hiddenSecretFile(o) {
    if (o.security === "psk")
        return secretLineFor("802-11-wireless-security.psk", o.password);
    return o.security === "eap" ? eapSecretFile(o.password) : "";
}

// Creates the profile and brings it up; when that fails, the profile goes again, so a wrong name
// or password leaves nothing behind that keeps probing.
function hiddenCommand(o) {
    const up = o.security === "open" ? 'nmcli --wait 60 connection up uuid "$u"' : 'nmcli --wait 60 connection up uuid "$u" passwd-file /dev/stdin';
    const script = 'export LC_ALL=C; u=$(nmcli connection add "$@" | grep -oE "[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}") && [ -n "$u" ] || exit 1; ' + up + '; s=$?; [ $s = 0 ] || nmcli connection delete uuid "$u" >/dev/null 2>&1; exit $s';
    return ["sh", "-c", script, "sh"].concat(hiddenProfileArgs(o));
}

// The form's line when joining failed, from nmcli's stderr.
function hiddenFailLine(security, stderr) {
    const lines = String(stderr || "").split("\n").map(l => l.trim()).filter(l => l.startsWith("Error:"));
    const last = (lines[lines.length - 1] || "").replace(/^Error:\s*/, "").replace(/^Connection activation failed:\s*/, "").replace(/\.$/, "");
    if (/could not be found|not found|ssid-not-found|no network/i.test(last))
        return "No network with this name is in reach.";
    if (security === "eap")
        return eapFailLine(stderr);
    if (/secrets were required|supplicant|authentication|timeout|timed out/i.test(last) || !last)
        return security === "psk" ? "Couldn't join. Check the name and the password." : "Couldn't join. Check the name.";
    return "Couldn't join: " + last;
}

// Captive portals (hotel, train): NetworkManager's connectivity check says "portal" when the
// network catches web requests and sends them to its sign-in page.

// The network's name in the sign-in line (a cable has no Wi-Fi name).
function portalName(ssid) {
    return ssid || "the network";
}

// The page to open: NetworkManager's own check address, which the portal catches and redirects to
// its sign-in page; it must be plain http (a portal can't catch https), else a plain http one.
function portalUrl(checkUri) {
    const u = String(checkUri || "").trim();
    return /^http:\/\/[^\s]+$/.test(u) ? u : "http://example.com/";
}

// `busctl get-property … ConnectivityCheckUri` prints `s "http://…"`.
function busString(text) {
    const m = /^s\s+"(.*)"\s*$/.exec(String(text || "").trim());
    return m ? m[1].replace(/\\(.)/g, "$1") : "";
}

// One step of the sign-in notice: state { notified: the network it went out for, "" }. One
// notification per network while it stays behind its portal; leaving that state starts over.
function portalStep(state, portal, name) {
    if (!portal)
        return { state: { notified: "" }, send: false };
    if ((state?.notified ?? "") === name)
        return { state: state, send: false };
    return { state: { notified: name }, send: true };
}

// The notification: { summary, body }.
function portalMessage(name) {
    return { summary: "Sign in to " + name, body: "This network wants you to sign in before it lets you on the internet. Click to open its page." };
}

// `nmcli -t -f GENERAL.CONNECTION,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS,IP6.GATEWAY,IP6.DNS
// device show <dev>`: one "FIELD[n]:value" line each, the value unescaped (IPv6 has colons).
// Returns { ip4, gateway4, dns4, ip6, gateway6, dns6 }: addresses without their prefix length;
// IPv6 only global ones (no fe80::), DNS lists in the order NetworkManager uses them.
function parseDeviceShow(text) {
    const out = { ip4: [], gateway4: "", dns4: [], ip6: [], gateway6: "", dns6: [] };
    for (const line of String(text || "").split("\n")) {
        const at = line.indexOf(":");
        if (at < 0)
            continue;
        const key = line.slice(0, at).replace(/\[\d+\]$/, "");
        const value = line.slice(at + 1).trim();
        if (value === "" || value === "--")
            continue;
        const bare = value.replace(/\/\d+$/, "");
        if (key === "IP4.ADDRESS")
            out.ip4.push(bare);
        else if (key === "IP4.GATEWAY")
            out.gateway4 = value;
        else if (key === "IP4.DNS")
            out.dns4.push(value);
        else if (key === "IP6.ADDRESS" && !/^fe80:/i.test(bare))
            out.ip6.push(bare);
        else if (key === "IP6.GATEWAY")
            out.gateway6 = value;
        else if (key === "IP6.DNS")
            out.dns6.push(value);
    }
    return out;
}

// `nmcli -t -f IN-USE,FREQ,CHAN,RATE device wifi list --rescan no ifname <dev>`: the access point
// in use ({ freq: MHz, channel, rate: "270 Mbit/s" }), null when none is.
function parseInUse(text) {
    for (const line of String(text || "").split("\n")) {
        const f = splitTerse(line);
        if (f[0] !== "*")
            continue;
        return { freq: parseInt(f[1], 10) || 0, channel: parseInt(f[2], 10) || 0, rate: (f[3] || "").trim() };
    }
    return null;
}

// "2.4 GHz", "5 GHz", "6 GHz" from a frequency in MHz, "" when unknown.
function band(freq) {
    if (freq >= 2400 && freq < 2500)
        return "2.4 GHz";
    if (freq >= 5150 && freq < 5925)
        return "5 GHz";
    if (freq >= 5925 && freq <= 7125)
        return "6 GHz";
    return "";
}

// The connected network's detail rows ({ label, value }), each left out while unknown.
// o: { signal (0..100), ap (parseInUse), ip (parseDeviceShow), security (lockLabel's words) }
function wifiDetails(o) {
    const rows = [];
    const add = (label, value) => {
        if (value)
            rows.push({ label: label, value: value });
    };
    const ap = o?.ap ?? null;
    const ip = o?.ip ?? {};
    add("Signal", o?.signal > 0 ? o.signal + "%" : "");
    add("Band", ap && band(ap.freq) ? band(ap.freq) + (ap.channel ? " · channel " + ap.channel : "") : "");
    add("Speed", ap?.rate ?? "");
    add("Security", o?.security ?? "");
    add("IP address", (ip.ip4 || []).join(", "));
    add("Gateway", ip.gateway4 || "");
    add("DNS", (ip.dns4 || []).concat(ip.dns6 || []).join(", "));
    add("IPv6 address", (ip.ip6 || []).slice(0, 2).join(", "));
    return rows;
}

// `nmcli -s -t -f 802-11-wireless.ssid,802-11-wireless.hidden,802-11-wireless-security.key-mgmt,
// 802-11-wireless-security.psk connection show uuid <uuid>`: { ssid, hidden, keyMgmt, password }.
// The value after the first colon is the whole value (a password may hold colons).
function parseShare(text) {
    const out = { ssid: "", hidden: false, keyMgmt: "", password: "" };
    for (const line of String(text || "").split("\n")) {
        const at = line.indexOf(":");
        if (at < 0)
            continue;
        const key = line.slice(0, at);
        const value = line.slice(at + 1);
        if (key === "802-11-wireless.ssid")
            out.ssid = value;
        else if (key === "802-11-wireless.hidden")
            out.hidden = value === "yes";
        else if (key === "802-11-wireless-security.key-mgmt")
            out.keyMgmt = value === "--" ? "" : value;
        else if (key === "802-11-wireless-security.psk")
            out.password = value;
    }
    return out;
}

// The text of a Wi-Fi QR code (the "WIFI:" scheme phones read): "" for a network it can't
// share (enterprise, WEP, a password that wasn't readable). share: parseShare's object.
function wifiQrText(share) {
    const esc = s => String(s).replace(/([\\;,:"])/g, "\\$1");
    if (!share || !share.ssid)
        return "";
    const k = share.keyMgmt;
    const hidden = share.hidden ? "H:true;" : "";
    // No security section (open) or OWE: no password. "none" is WEP: not shared.
    if (k === "" || k === "owe")
        return "WIFI:T:nopass;S:" + esc(share.ssid) + ";" + hidden + ";";
    if ((k === "wpa-psk" || k === "sae") && share.password)
        return "WIFI:T:WPA;S:" + esc(share.ssid) + ";P:" + esc(share.password) + ";" + hidden + ";";
    return "";
}

// Why a network's password can't be shown, in plain words ("" when it can).
function shareFailLine(share, exitCode) {
    if (exitCode !== 0)
        return "Couldn't read the password";
    if (!share || !share.ssid)
        return "Not a saved network";
    const k = share.keyMgmt;
    if (k === "wpa-eap" || k === "wpa-eap-suite-b-192")
        return "Enterprise networks can't be shared";
    if ((k === "wpa-psk" || k === "sae") && !share.password)
        return "The password isn't stored on this computer";
    return wifiQrText(share) ? "" : "This network can't be shared";
}

// `nmcli -t -f GENERAL.DEVICE,GENERAL.TYPE,GENERAL.STATE,GENERAL.CONNECTION,CAPABILITIES.SPEED,
// IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS,IP6.GATEWAY,IP6.DNS device show`: one block per
// device, an empty line between. Returns the wired ones, in nmcli's order: { device, state
// (NetworkManager's number: 20 no cable, 30 off, 40-90 connecting, 100 connected), connection
// (the profile's name, "" when none), speed (Mbit/s, 0 unknown), ip (parseDeviceShow) }.
function parseWired(text) {
    const out = [];
    for (const block of String(text || "").split(/\n\s*\n/)) {
        const f = {};
        for (const line of block.split("\n")) {
            const at = line.indexOf(":");
            if (at > 0 && !(line.slice(0, at) in f))
                f[line.slice(0, at)] = line.slice(at + 1).trim();
        }
        if (f["GENERAL.TYPE"] !== "ethernet")
            continue;
        const conn = f["GENERAL.CONNECTION"] || "";
        out.push({
            device: f["GENERAL.DEVICE"] || "",
            state: parseInt(f["GENERAL.STATE"], 10) || 0,
            connection: conn === "--" ? "" : conn,
            speed: parseInt(f["CAPABILITIES.SPEED"], 10) || 0,
            ip: parseDeviceShow(block)
        });
    }
    return out;
}

// A link speed in Mbit/s as text: "100 Mbit/s", "1 Gbit/s", "2.5 Gbit/s"; "" when unknown.
function linkSpeed(mbit) {
    if (!(mbit > 0))
        return "";
    return mbit >= 1000 ? (Math.round(mbit / 100) / 10) + " Gbit/s" : mbit + " Mbit/s";
}

// Whether a wired device is on: connected or on its way there.
function wiredOn(w) {
    return !!w && w.state >= 40 && w.state <= 100;
}

// A wired device's line: "Connected · 1 Gbit/s", "No cable", "Off", "Connecting…".
function wiredLine(w) {
    const s = w?.state ?? 0;
    if (s === 100)
        return "Connected" + (linkSpeed(w.speed) ? " · " + linkSpeed(w.speed) : "");
    if (s >= 40 && s < 100)
        return "Connecting…";
    if (s > 100)
        return "Disconnecting…";
    if (s === 30)
        return "Off";
    if (s === 20)
        return "No cable";
    if (s === 10)
        return "Not managed by NetworkManager";
    return "";
}

// The connected wired devices' detail rows ({ label, value }), each left out while unknown; with
// more than one wired device each label names its device ("Gateway (enp3s0)").
function wiredDetails(list) {
    const rows = [];
    const many = (list || []).length > 1;
    for (const w of list || []) {
        if (w.state !== 100)
            continue;
        const ip = w.ip || {};
        const add = (label, value) => {
            if (value)
                rows.push({ label: many ? label + " (" + w.device + ")" : label, value: value });
        };
        add("Connection", w.connection);
        add("Speed", linkSpeed(w.speed));
        add("IP address", (ip.ip4 || []).join(", "));
        add("Gateway", ip.gateway4 || "");
        add("DNS", (ip.dns4 || []).concat(ip.dns6 || []).join(", "));
        add("IPv6 address", (ip.ip6 || []).slice(0, 2).join(", "));
    }
    return rows;
}
