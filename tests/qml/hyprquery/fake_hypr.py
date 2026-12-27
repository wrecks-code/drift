"""A stand-in for Hyprland's request socket (tests/qml/hyprquery): `j/<what>` or
`[[BATCH]]j/a;j/b`, one connection per request, closed after the answer. Logs each request to
stdout. Run: fake_hypr.py <socket path> [renamed]

`renamed`: the state Quickshell's own Hyprland objects can end up in. Workspaces renamed
("chat" is 21, "web" 121 …), an empty one ("22"), the event socket next to the request socket,
and monitors and workspaces answered late, so a refresh from QML is still open when Quickshell's
own first read would start.
Their ids then come out -1 in Quickshell (kit/qs/hypr.js says why)."""
import json
import os
import socket
import sys
import threading
import time

DATA = {
    "monitors": [{"id": 0, "name": "DP-1", "focused": True, "activeWorkspace": {"id": 1}}, {"id": 1, "name": "DP-2", "activeWorkspace": {"id": 4}}],
    "workspaces": [{"id": 1, "monitor": "DP-1"}, {"id": 2, "monitor": "DP-1"}, {"id": 4, "monitor": "DP-2"}],
    "clients": [{"address": "0x1", "title": "a;b\nc"}, {"address": "0x2", "title": "x"}],
    "cursorpos": {"x": 5, "y": 7},
}

RENAMED = {
    "monitors": [
        {"id": 0, "name": "DP-1", "description": "Fake A", "focused": True, "activeWorkspace": {"id": 21, "name": "chat"}},
        {"id": 1, "name": "DP-2", "description": "Fake B", "focused": False, "activeWorkspace": {"id": 121, "name": "web"}},
    ],
    "workspaces": [
        {"id": 21, "name": "chat", "monitor": "DP-1", "monitorID": 0, "windows": 1},
        {"id": 22, "name": "22", "monitor": "DP-1", "monitorID": 0, "windows": 0},
        {"id": 121, "name": "web", "monitor": "DP-2", "monitorID": 1, "windows": 1},
        {"id": 122, "name": "ide", "monitor": "DP-2", "monitorID": 1, "windows": 1},
    ],
    "clients": [
        {"address": "0x10", "mapped": True, "hidden": False, "monitor": 0, "workspace": {"id": 21, "name": "chat"}, "class": "chat", "title": "c", "focusHistoryID": 0},
        {"address": "0x11", "mapped": True, "hidden": False, "monitor": 1, "workspace": {"id": 121, "name": "web"}, "class": "web", "title": "w", "focusHistoryID": 1},
        {"address": "0x12", "mapped": True, "hidden": False, "monitor": 1, "workspace": {"id": 122, "name": "ide"}, "class": "ide", "title": "i", "focusHistoryID": 2},
    ],
    "status": {"configProvider": "lua", "backend": "drm"},
}


def answer(conn, msg):
    cmds = msg[len("[[BATCH]]"):].split(";") if msg.startswith("[[BATCH]]") else [msg]
    names = [c[2:] if c.startswith("j/") else c for c in cmds]
    if "hang" in names:
        conn.sendall(b'{\n    "x": ')
        time.sleep(5)
        return
    # Quickshell's own first read is skipped while a read from QML is still open.
    # Quickshell asks one at a time; HyprQuery's batch is answered at once.
    if DATA is RENAMED and len(names) == 1 and names[0] in ("monitors", "workspaces"):
        time.sleep(1)
    if "slowmonitors" in names:
        time.sleep(0.3)
    out = []
    for n in names:
        key = "monitors" if n == "slowmonitors" else n
        out.append(json.dumps(DATA[key], indent=4) if key in DATA else "unknown request")
    text = "\n\n\n".join(out).encode()
    # In pieces for HyprQuery; whole for Quickshell, which reads only the first piece.
    if "clients" in names and DATA is not RENAMED:
        for i in range(3):
            conn.sendall(text[i * len(text) // 3:(i + 1) * len(text) // 3])
            time.sleep(0.04)
    else:
        conn.sendall(text)


def serve(conn):
    with conn:
        msg = conn.recv(65536).decode()
        print("REQUEST " + msg, flush=True)
        answer(conn, msg)


def events(path):
    """The event socket: Quickshell connects and reads; nothing happens in the test."""
    srv = socket.socket(socket.AF_UNIX)
    srv.bind(path)
    srv.listen(4)
    held = []
    while True:
        conn, _ = srv.accept()
        held.append(conn)


def main():
    global DATA
    path = sys.argv[1]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if sys.argv[2:] == ["renamed"]:
        DATA = RENAMED
        threading.Thread(target=events, args=(os.path.join(os.path.dirname(path), ".socket2.sock"),), daemon=True).start()
    srv = socket.socket(socket.AF_UNIX)
    srv.bind(path)
    srv.listen(16)
    print("READY", flush=True)
    while True:
        conn, _ = srv.accept()
        threading.Thread(target=serve, args=(conn,), daemon=True).start()


if __name__ == "__main__":
    main()
