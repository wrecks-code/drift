"""Run inside the sandbox of `drift try` (check.py enters it): what a program in there can reach, as
JSON. It asks the real programs by their full path, not the stand-ins, and does what a misbehaving
one would: write next to the system's files, look for the desktop's sockets."""
import json
import os
import subprocess
import sys
from pathlib import Path

repo, homes = sys.argv[1], sys.argv[2:]
runtime = os.environ["XDG_RUNTIME_DIR"]


def answers(*argv):
    try:
        return subprocess.run(argv, capture_output=True, timeout=20).returncode == 0
    except FileNotFoundError:
        return False


def writable(folder):
    try:
        path = Path(folder) / f"drift-try-check-{os.getpid()}"
        path.touch()
        path.unlink()
        return True
    except OSError:
        return False


mounts = []
for line in Path("/proc/self/mountinfo").read_text().splitlines():
    fields = line.split()
    if "rw" in fields[5].split(","):
        mounts.append((fields[4], fields[fields.index("-") + 1]))
print(json.dumps({
    "reached": [p for p in ("/run/systemd", "/run/dbus", "/run/NetworkManager", "/run/pipewire", "/dev/input", "/dev/snd", "/dev/rfkill",
                            "/dev/uinput", "/tmp/.X11-unix", f"{runtime}/systemd", f"{runtime}/bus", f"{runtime}/keyring", f"{runtime}/gcr",
                            f"{runtime}/gnupg", f"{runtime}/pulse") if os.path.exists(p)] + [str(p) for p in Path("/dev").glob("i2c-*")],
    "answered": [" ".join(c) for c in (("/usr/bin/systemctl", "--user", "show-environment"), ("/usr/bin/systemctl", "show-environment"),
                                       ("/usr/bin/loginctl", "list-sessions"), ("/usr/bin/nmcli", "general"),
                                       ("/usr/bin/bluetoothctl", "--timeout", "2", "list")) if answers(*c)],
    "written": [p for p in ("/usr/share", "/etc", "/var/lib", repo) if writable(p)],
    # Everything that takes a write is in memory; the graphics card's devices take commands, not files.
    "disks": [m for m, kind in mounts if kind not in ("tmpfs", "devtmpfs", "devpts", "proc", "mqueue")],
    "marker": [h for h in homes if (Path(h) / "drift-try-marker").exists()],
    "processes": sorted({(p / "comm").read_text().strip() for p in Path("/proc").glob("[0-9]*") if (p / "comm").exists()}),
    "env": dict(os.environ),
}))
