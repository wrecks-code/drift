"""Hyprland's request socket for the headless suites: HyprQuery talks to the socket that
DRIFT_HYPR_SOCKET names, and this answers each request with the suite's own `hyprctl` stand-in
(`<stubs>/hyprctl -j <what>`, run with the test's HOME), as hyprctl answered before. Without a
stand-in the connection closes unanswered: HyprQuery gets null, as with no hyprctl."""
import os
import socket
import subprocess
import threading
from contextlib import contextmanager
from pathlib import Path


def _answer(conn, stubs, home):
    with conn:
        conn.settimeout(5)
        try:
            msg = conn.recv(65536).decode()
        except OSError:
            return
        stub = Path(stubs) / "hyprctl"
        if not stub.exists():
            return
        cmds = msg[len("[[BATCH]]"):].split(";") if msg.startswith("[[BATCH]]") else [msg]
        out = []
        for c in cmds:
            args = c[2:].split() if c.startswith("j/") else c.split()
            r = subprocess.run([str(stub), "-j", *args], capture_output=True, text=True, timeout=10,
                               env={**os.environ, "HOME": str(home)})
            out.append(r.stdout.strip())
        try:
            conn.sendall("\n\n\n".join(out).encode())
        except OSError:
            pass


@contextmanager
def hypr_socket(path, stubs, home):
    """Serves `path` while the block runs."""
    srv = socket.socket(socket.AF_UNIX)
    srv.bind(str(path))
    srv.listen(32)
    srv.settimeout(0.2)
    stop = threading.Event()

    def serve():
        while not stop.is_set():
            try:
                conn, _ = srv.accept()
            except (TimeoutError, socket.timeout):
                continue
            except OSError:
                return
            threading.Thread(target=_answer, args=(conn, stubs, home), daemon=True).start()

    t = threading.Thread(target=serve, daemon=True)
    t.start()
    try:
        yield
    finally:
        stop.set()
        t.join(1)
        srv.close()
