"""`drift greeter`: Drift's login screen for greetd, on a machine that logs in through greetd
(one with GDM keeps it). greetd runs its `default_session` command as the
`greeter` user, who can't read a home: so the greeter, a copy of the kit and the look (colours,
style, clock format, the wallpaper, fonts installed in the home) are copied to SHARE below, and
the look stays as it was until the next `drift greeter install` (`drift setup` runs it when the copy
is older than the checkout's greeter; `drift doctor` says so).

  drift greeter install [--dry-run]  copy it, install BIN, point greetd's
                                     default_session at it (config.toml kept as .drift-backup first)
  drift greeter off                  put greetd's config back as it was
  drift greeter                      what greetd runs now

Root runs one script through sudo (pkexec without a terminal); a sandbox (DRIFT_HOME) prints it.
greetd reads its config when it starts: the change shows at the next boot."""
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

from .common import fix as repair, rel, report, run
from .paths import DRIFT_CONFIG, DRIFT_SETTINGS, DRIFT_STATE, HOME, KIT, LIVE, REPO, SURFACES

# The system's paths; DRIFT_SYSROOT puts them under a folder for the tests.
SYSROOT = os.environ.get("DRIFT_SYSROOT", "")
SHARE = "/usr/local/share/drift-greeter"  # the greeter, its kit and look, read by the greeter user
BIN = "/usr/local/bin/drift-greeter"  # greetd's default_session command
CACHE = "/var/cache/drift-greeter"  # its own: the last user and session, Quickshell's cache
GREETD = "/etc/greetd/config.toml"
BACKUP = GREETD + ".drift-backup"
COMMAND = "drift-greeter"
SCRIPT = "session/drift-greeter"
# What of the settings the greeter shows: the style (font, corners, motion) and the clock's format.
LOOK = {"driftStyle": None, "driftRegion": ("dateLanguage", "timeFormat")}
ICON_FONT = "Material Symbols Rounded"


def sys_path(p):
    return Path(SYSROOT + p)


def config_text():
    try:
        return sys_path(GREETD).read_text()
    except OSError:
        return None


def default_session(text):
    """(command, user) of greetd's [default_session]; (None, None) when it has none or doesn't parse."""
    try:
        s = tomllib.loads(text or "").get("default_session") or {}
    except tomllib.TOMLDecodeError:
        return None, None
    return s.get("command"), s.get("user", "greeter")


def uses_drift(command):
    try:
        words = shlex.split(command or "")
    except ValueError:
        return False
    return bool(words) and os.path.basename(words[0]) == COMMAND


def with_command(text, command):
    """greetd's config with [default_session] command = `command`, every other line as it was."""
    lines = text.splitlines()
    line = f"command = {json.dumps(command)}"
    section, start = None, None
    for i, l in enumerate(lines):
        m = re.match(r"\s*\[([^\]]+)\]\s*$", l)
        if m:
            if section == "default_session":
                break
            section = m.group(1).strip()
            if section == "default_session":
                start = i
            continue
        if section == "default_session" and re.match(r"\s*command\s*=", l):
            lines[i] = line
            return "\n".join(lines) + "\n"
    if start is None:
        return "\n".join(lines + ["", "[default_session]", line, 'user = "greeter"']) + "\n"
    lines.insert(start + 1, line)
    return "\n".join(lines) + "\n"


def stamp(repo=REPO):
    """The version of the greeter's files: the git trees of the greeter, the kit and the script."""
    code, out = run(["git", "-C", str(repo), "rev-parse", "HEAD:surfaces/greeter", "HEAD:kit", f"HEAD:{SCRIPT}"], timeout=15)
    return " ".join(out.split()) if code == 0 else "unknown"


def installed_stamp():
    try:
        return sys_path(SHARE + "/VERSION").read_text().strip()
    except OSError:
        return None


def look_settings():
    try:
        store = json.loads(DRIFT_SETTINGS.read_text())
    except (OSError, ValueError):
        store = {}
    out = {"$version": store.get("$version", 1)}
    for sid, keys in LOOK.items():
        if isinstance(store.get(sid), dict):
            out[sid] = dict(store[sid]) if keys is None else {k: v for k, v in store[sid].items() if k in keys}
    return out


def wallpaper():
    """The desktop's picture now (session.json `wallpaperPath`), None without one."""
    try:
        path = json.loads((DRIFT_STATE / "session.json").read_text()).get("wallpaperPath") or ""
    except (OSError, ValueError, AttributeError):
        return None
    path = os.path.expanduser(path.removeprefix("file://"))
    return Path(path) if path and Path(path).is_file() else None


def home_fonts(style):
    """Font files of the style's fonts and the icon font that live in the home (fc-list)."""
    out = []
    for family in {style.get("font"), style.get("monoFont"), ICON_FONT} - {None, ""}:
        code, files = run(["fc-list", "-f", "%{file}\n", f":family={family}"], timeout=15)
        for path in files.split("\n") if code == 0 else []:
            path = path.strip()
            if path and Path(path).is_relative_to(HOME) and Path(path).is_file() and Path(path) not in out:
                out.append(Path(path))
    return out


def stage(dest, fallback):
    """What goes to SHARE, built in `dest`: the greeter's files, the kit
    (links followed), look/drift/{settings.json,colors.json,greeter.json,<wallpaper>}, fonts/,
    fallback (the login screen's command before) and VERSION."""
    dest.mkdir(parents=True, exist_ok=True)
    for f in (SURFACES / "greeter").iterdir():
        if f.name != "kit" and f.is_file():
            shutil.copy(f, dest / f.name)
    shutil.copytree(KIT, dest / "kit", symlinks=False)
    look = dest / "look/drift"
    look.mkdir(parents=True)
    settings = look_settings()
    (look / "settings.json").write_text(json.dumps(settings, indent=1) + "\n")
    if (DRIFT_CONFIG / "colors.json").is_file():
        shutil.copy(DRIFT_CONFIG / "colors.json", look / "colors.json")
    info = {}
    pic = wallpaper()
    if pic:
        info["wallpaper"] = "wallpaper" + pic.suffix.lower()
        shutil.copy(pic, look / info["wallpaper"])
    (look / "greeter.json").write_text(json.dumps(info) + "\n")
    fonts = home_fonts(settings.get("driftStyle", {}))
    if fonts:
        (dest / "fonts").mkdir()
        for f in fonts:
            shutil.copy(f, dest / "fonts" / f.name)
    (dest / "fallback").write_text((fallback or "") + "\n")
    (dest / "VERSION").write_text(stamp() + "\n")
    return dest


def install_script(staged, config, user):
    """The one root script: the files into place (whole, so nothing old stays), the cache folder
    for the greeter user, greetd's config kept once as .drift-backup and replaced."""
    q = shlex.quote
    return " && ".join([
        "set -e",
        f"rm -rf {SHARE}.new", f"cp -r {q(str(staged))} {SHARE}.new", f"chmod -R u=rwX,go=rX {SHARE}.new",
        f"rm -rf {SHARE}", f"mv {SHARE}.new {SHARE}",
        f"install -Dm 755 {q(str(REPO / SCRIPT))} {BIN}",
        f"install -d -m 755 -o {q(user)} -g \"$(id -gn {q(user)})\" {CACHE}",
        f"[ -e {BACKUP} ] || cp -p {GREETD} {BACKUP}",
        f"install -m 644 {q(str(config))} {GREETD}",
    ])


def run_root(script, dry_run=False):
    if dry_run or not LIVE:
        print("as root: " + script.replace(" && ", "\n  "))
        return True
    from .setup import run_root as setup_root
    return setup_root(script)


def install_cmd(dry_run=False):
    """0 when the greeter is in place (or would be), else 1."""
    text = config_text()
    if text is None:
        report("FAIL", f"greeter: no {GREETD}: this machine doesn't log in through greetd (its own login screen stays)")
        return 1
    command, user = default_session(text)
    if command is None:
        report("FAIL", f"greeter: {GREETD} has no [default_session] command, or doesn't parse")
        return 1
    missing = [p for p in ("cage", "qs") if not shutil.which(p)]
    if missing and LIVE:
        report("FAIL", f"greeter: {' and '.join(missing)} not installed (`drift deps` names the package)")
        return 1
    fallback = command if not uses_drift(command) else read_fallback()
    with tempfile.TemporaryDirectory(prefix="drift-greeter-") as tmp:
        os.chmod(tmp, 0o755)
        staged = stage(Path(tmp) / "share", fallback)
        config = Path(tmp) / "config.toml"
        config.write_text(with_command(text, COMMAND))
        ok = run_root(install_script(staged, config, user or "greeter"), dry_run)
    if ok and not dry_run:
        report("ok", f"greeter: installed; greetd shows it from the next boot (before: {fallback or 'none'}, kept as the fallback)")
    return 0 if ok else 1


def read_fallback():
    try:
        return sys_path(SHARE + "/fallback").read_text().strip()
    except OSError:
        return ""


def off_cmd(dry_run=False):
    text = config_text()
    if text is None or not uses_drift(default_session(text)[0]):
        report("ok", "greeter: greetd doesn't run Drift's greeter; nothing to do")
        return 0
    if sys_path(BACKUP).is_file():
        script = f"cp -p {BACKUP} {GREETD}"
    else:
        fallback = read_fallback() or "agreety --cmd start-hyprland"
        with tempfile.NamedTemporaryFile("w", prefix="drift-greetd-", suffix=".toml", delete=False) as f:
            f.write(with_command(text, fallback))
        os.chmod(f.name, 0o644)
        script = f"install -m 644 {shlex.quote(f.name)} {GREETD}"
    ok = run_root(script, dry_run)
    if ok and not dry_run:
        report("ok", "greeter: greetd's config is as before; it shows from the next boot")
    return 0 if ok else 1


def status_cmd():
    text = config_text()
    if text is None:
        print(f"no greetd here ({GREETD}): the machine's own login screen")
        return 0
    command, _ = default_session(text)
    print(f"greetd runs: {command}")
    print("Drift's greeter: " + (("installed, " + ("up to date" if installed_stamp() == stamp() else "older than this checkout (`drift greeter install`)"))
                                  if uses_drift(command) else "off (`drift greeter install`)"))
    return 0


def greeter_cmd(action="", dry_run=False):
    if action == "install":
        return install_cmd(dry_run)
    if action == "off":
        return off_cmd(dry_run)
    return status_cmd()


def greetd_enabled():
    """greetd is the machine's login screen: its package alone (`drift deps` brings it) logs nobody in."""
    return run(["systemctl", "is-enabled", "greetd"])[1].strip() == "enabled"


def setup_install():
    """The greeter step of `drift setup`: cage, which only Drift's greeter needs, and the greeter."""
    from . import deps
    cmd = deps.command(deps.missing({"cage"}), deps.distro()[0]) if deps.distro()[0] else None
    argv = deps.install_argv(cmd) if cmd else None
    if argv:
        print(f"$ {shlex.join(argv)}", flush=True)
        subprocess.run(argv)
    return install_cmd() == 0


def todo():
    """What `drift setup` does for the greeter: "" when nothing (no greetd, or it is up to date)."""
    text = config_text()
    if text is None or (LIVE and not greetd_enabled()):
        return ""
    command, _ = default_session(text)
    if not uses_drift(command):
        return "install Drift's greeter for greetd (`drift greeter install`)"
    return "" if installed_stamp() == stamp() else "copy the greeter again: the checkout's is newer (`drift greeter install`)"


def check():
    """`drift doctor`: greetd's default_session points at an installed greeter, as new as the checkout."""
    text = config_text()
    if text is None:
        return
    command, _ = default_session(text)
    if not uses_drift(command):
        # no-fix: the user's choice (`drift greeter install` changes the login screen)
        report("ok", f"login screen: greetd runs {command or 'nothing'} (`drift greeter install` for Drift's)")
        return
    gone = [p for p in (BIN, SHARE + "/shell.qml") if not sys_path(p).is_file()]
    if gone:
        report("FAIL", f"login screen: greetd runs drift-greeter but {', '.join(gone)} is missing: it falls back to the old login", fix=repair("drift", "greeter", "install"))
    elif LIVE and not shutil.which("cage"):
        # no-fix: a package (`drift deps`)
        report("FAIL", "login screen: cage is not installed: the greeter falls back to the old login (`drift deps`)")
    elif installed_stamp() != stamp():
        report("WARN", "login screen: the greeter's copy is older than the checkout (`drift greeter install`)", fix=repair("drift", "greeter", "install"))
    else:
        report("ok", "login screen: Drift's greeter, up to date")
