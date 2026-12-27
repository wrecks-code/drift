# Network

Reference for `parts/wifi/` and `parts/wifi/drift-nm-agent`.

Wi-Fi passwords that NetworkManager itself asks for (a forgotten or wrong one, `nmcli`, WPA-Enterprise) come from Drift: the bar runs `drift-nm-agent`, a NetworkManager secret agent (`RegisterWithCapabilities`, identifier `drift.nm-agent`), through the kit's Network service (module `secrets`) and shows `parts/wifi/SecretPrompt.qml`.

## Settings

Scanning: the Settings page and Quick Settings hold the scanner while they show the networks (`ServiceRef { service: Network; modules: ["scan"]; active: page.visible }`, `kit/services/WifiScan.qml`; the page also holds `details`): Quickshell's scanner on the adapter there is now (NetworkManager scans about every 10 s), switched over when the adapter shows up late or Wi-Fi comes back on, with one scan right away each time. "Scan" runs `nmcli device wifi list --rescan yes ifname <dev>`, which returns once NetworkManager's scan ended ("Searching…" meanwhile).

The Wired card shows while NetworkManager knows a wired device (a dock's USB adapter counts, with or without a cable): `nmcli -t -f GENERAL.*,CAPABILITIES.SPEED,IP4.*,IP6.* device show` (`network.js` `parseWired`), read with the details and again on every change; a switch per device runs `nmcli device connect|disconnect <dev>`. Quick Settings' Wi-Fi page names the cable on top while it is connected.

The Connection card reads `nmcli device show <dev>` (addresses, gateway, DNS) and the access point in use from `nmcli device wifi list --rescan no` (band, channel, speed) while the page is open, again on every change `nmcli monitor` reports. "Show code" reads the saved password with `nmcli -s -t -f … connection show uuid <uuid>` (no secret on a command line); the Network service holds it only while the code shows, forgets it on Hide, when the page closes or the network changes, and never logs it. The code is the `WIFI:` text phones read (`network.js` `wifiQrText`); enterprise and WEP networks and passwords kept by an agent (keyring) are not shared, the row says why.


## Programs

- It answers Wi-Fi requests (PSK, WEP, 802.1X) and VPN sign-ins, and keeps nothing itself: NetworkManager stores the answer in the profile unless its flags say otherwise (agent-owned secrets are asked every time).
- A changed WPA-Enterprise user name can't be returned as a secret, so the agent saves it to the profile and brings the connection up again (password from a file in `$XDG_RUNTIME_DIR`, never on a command line).
- A VPN goes the way nm-applet and GNOME Shell take it, through the auth dialog its plugin's `.name` file names (`/etc/NetworkManager/VPN`, `/usr/lib/NetworkManager/VPN`): a dialog with an external UI mode (OpenVPN, PPTP) only says what it needs and Drift's prompt asks for it with its labels; any other dialog (OpenConnect: password, one-time code, web sign-in) is its own window, and the VPN tile and list say "Signing in …" while it is open; a plugin without a dialog gets the prompt with the fields NetworkManager's hints name.
- Nobody answering within 115 s, or Cancel, ends it cleanly (QUIT to the dialog, SIGTERM if it stays), and the tile says why it failed in plain words.

## Decisions

- WireGuard keys stay with other agents.
- No nm-applet: two agents would both ask.
