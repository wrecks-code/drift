"""What was there before Drift: the one place that remembers a file or a desktop setting (gsettings)
of the user's before Drift writes it for the first time, and puts it back in `drift uninstall`.

Drift's own files live in Drift's own folders. The few outside them (GTK's, Qt's, Ghostty's and
hyprtoolkit's colours, the `require("drift")` line) go through here:

    remember(path, text)     before `text` is written to path
    remember_key(key, now, new)   before a gsettings key changes
    put_back(say)            `drift uninstall`

The first state is kept in ~/.local/share/drift-backups/before-drift/ and never pruned. A file that
is no longer as Drift left it has the user's own changes in it: it stays, and is named."""
import hashlib
import json
import shutil
from pathlib import Path

from .common import rel, report, run
from .helpers import write_atomic
from .paths import BACKUPS, DRIFT_CONFIG, HOME, LIVE

FOLDER = BACKUPS / "before-drift"
INDEX = FOLDER / "index.json"
SCHEMA = "org.gnome.desktop.interface"
REQUIRE = 'require("drift")\n'
# The head of a file that is Drift's from end to end: on an install older than this module it is
# already there at the first remember(), and no original of the user's.
OURS = b"Written by `drift theme`"


def load():
    try:
        data = json.loads(INDEX.read_text())
    except (OSError, ValueError):
        data = {}
    return {"files": {}, "keys": {}, "hyprland": {}, **data}


def save(data):
    if any(data.values()):
        write_atomic(INDEX, json.dumps(data, indent=1, sort_keys=True) + "\n")
    else:
        INDEX.unlink(missing_ok=True)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def kept(path):
    """Where the first version of `path` is kept."""
    return FOLDER / "files" / (path.relative_to(HOME) if path.is_relative_to(HOME) else path.relative_to(path.anchor))


def set_aside(copy):
    """A copy an earlier install kept is never overwritten: it becomes <name>.1, .2, …"""
    if copy.is_symlink() or copy.exists():
        n = 1
        while (to := copy.with_name(f"{copy.name}.{n}")).is_symlink() or to.exists():
            n += 1
        copy.rename(to)


def remember(path, text):
    if path.is_relative_to(DRIFT_CONFIG):
        return
    data = load()
    entry = data["files"].get(str(path))
    if entry is None:
        there = path.is_symlink() or (path.exists() and OURS not in path.read_bytes()[:300])
        if there:
            kept(path).parent.mkdir(parents=True, exist_ok=True)
            set_aside(kept(path))
            shutil.copy2(path, kept(path), follow_symlinks=False)
            report("ok", f"kept your {rel(path)} in {rel(kept(path).parent)}; `drift uninstall` puts it back")
        entry = data["files"][str(path)] = {"there": there}
    entry["wrote"] = sha(text.encode())
    save(data)


def remember_key(key, now, new):
    data = load()
    entry = data["keys"].setdefault(key, {"was": now})
    entry["wrote"] = str(new)
    save(data)


def remember_hyprland(path, how):
    """`how`: "new" (setup wrote the whole file) or "line" (it added REQUIRE to the user's)."""
    data = load()
    data["hyprland"] = {"path": str(path), "how": how}
    save(data)


def put_back_file(path, entry, say):
    """The line for uninstall's "left:" list when the file stays as it is, else None."""
    if not path.exists() and not path.is_symlink():
        return None
    if path.is_symlink() or sha(path.read_bytes()) != entry.get("wrote"):
        first = f"; the one from before Drift is {rel(kept(path))}" if entry["there"] else ""
        return f"{rel(path)}: changed since Drift wrote it{first}"
    if not entry["there"]:
        if not say:
            path.unlink()
        report("ok", f"{say}removed {rel(path)} (Drift's own)")
    elif not (kept(path).exists() or kept(path).is_symlink()):
        return f"{rel(path)}: Drift's; the copy from before is gone from {rel(FOLDER)}"
    else:
        if not say:
            path.unlink()
            shutil.copy2(kept(path), path, follow_symlinks=False)
        report("ok", f"{say}put back your {rel(path)}")
    return None


def put_back_keys(keys, say):
    back = []
    for key, entry in sorted(keys.items()) if LIVE and shutil.which("gsettings") else []:
        code, now = run(["gsettings", "get", SCHEMA, key])
        if code == 0 and now.strip().strip("'") == entry["wrote"]:
            if not say:
                run(["gsettings", "set", SCHEMA, key, entry["was"]])
            back.append(key)
    if back:
        report("ok", f"{say}put back the desktop settings {', '.join(back)} (gsettings)")


def put_back_hyprland(entry, say):
    from .setup import NEW_HYPRLAND
    path = Path(entry["path"])
    try:
        text = path.read_text()
        if entry["how"] == "new" and text == NEW_HYPRLAND:
            if not say:
                path.unlink()
            report("ok", f"{say}removed {rel(path)} (`drift setup` wrote it)")
        elif REQUIRE in text:
            if not say:
                path.write_text(text.replace(REQUIRE, "", 1))
            report("ok", f"{say}took `require(\"drift\")` out of {rel(path)}")
    except OSError as e:
        report("WARN", f"{rel(path)}: {e.strerror}: take the line `require(\"drift\")` out yourself")


def put_back(dry_run=False):
    """Everything as it was before Drift. (the lines about what stays, the folders of removed files)."""
    say = "would have " if dry_run else ""
    data = load()
    left, folders = [], []
    for name, entry in sorted(data["files"].items()):
        path = Path(name)
        stays = put_back_file(path, entry, say)
        if stays:
            left.append(stays)
        else:
            folders.append(path.parent)
    put_back_keys(data["keys"], say)
    if data["hyprland"]:
        put_back_hyprland(data["hyprland"], say)
        folders.append(Path(data["hyprland"]["path"]).parent)
    if not dry_run:
        # A later install starts over with what it finds then; the copies stay.
        INDEX.unlink(missing_ok=True)
    return left, folders
