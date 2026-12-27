"""A stand-in Hyprland for the headless three-monitor suites (tests/qml/<surface>/windows.qml):
the request socket answers `j/<what>` (and `[[BATCH]]` of them) from a JSON file of the suite and
logs every request, a dispatch too, one line each to `<socket folder>/requests.log`; the event
socket sends what the QML test writes to `<socket folder>/events` (Hyprland's `name>>data` lines,
the file only growing), to every connection. The QML test changes what it answers by writing the
JSON file.
Run: fake_hypr.py <folder of .socket.sock> <data.json>"""
import json
import os
import socket
import sys
import threading
import time


def answer(msg, data_file):
    try:
        data = json.loads(open(data_file).read())
    except (OSError, ValueError):
        data = {}
    body = msg[len("[[BATCH]]"):] if msg.startswith("[[BATCH]]") else msg
    out = []
    for cmd in body.split(";"):
        cmd = cmd.strip()
        name = cmd[2:] if cmd.startswith("j/") else cmd
        if name in data:
            out.append(json.dumps(data[name]))
        elif cmd.startswith("dispatch") or cmd.startswith("j/dispatch"):
            out.append("ok")
        else:
            out.append("unknown request")
    return "\n\n\n".join(out)


def serve(conn, folder, data_file, lock):
    with conn:
        msg = conn.recv(65536).decode(errors="replace")
        with lock, open(os.path.join(folder, "requests.log"), "a") as log:
            log.write(msg.replace("\n", " ") + "\n")
        conn.sendall(answer(msg, data_file).encode())


def events(path, held):
    srv = socket.socket(socket.AF_UNIX)
    srv.bind(path)
    srv.listen(8)
    while True:
        conn, _ = srv.accept()
        held.append(conn)


def pump(events_file, held):
    """Sends what was added to the events file since the last look, every 50 ms."""
    sent = 0
    while True:
        time.sleep(0.05)
        try:
            with open(events_file) as f:
                text = f.read()
        except OSError:
            continue
        if len(text) <= sent:
            continue
        new, sent = text[sent:], len(text)
        for conn in list(held):
            try:
                conn.sendall(new.encode())
            except OSError:
                held.remove(conn)


def main():
    folder, data_file = sys.argv[1], sys.argv[2]
    os.makedirs(folder, exist_ok=True)
    held = []
    threading.Thread(target=events, args=(os.path.join(folder, ".socket2.sock"), held), daemon=True).start()
    threading.Thread(target=pump, args=(os.path.join(folder, "events"), held), daemon=True).start()
    srv = socket.socket(socket.AF_UNIX)
    srv.bind(os.path.join(folder, ".socket.sock"))
    srv.listen(32)
    lock = threading.Lock()
    print("READY", flush=True)
    while True:
        conn, _ = srv.accept()
        threading.Thread(target=serve, args=(conn, folder, data_file, lock), daemon=True).start()


if __name__ == "__main__":
    main()
