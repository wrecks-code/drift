"""`drift doctor`: lint, the install and the live system."""
import json
import os
import time
import re
import shlex
import shutil
import tomllib
from pathlib import Path

from . import common, deny, schema
from .apply import generated, load, lua, read_store, shared, values
from .common import fix as repair, load_json, rel, report, run
from .reload import new_qmldirs, started_at
from .helpers import PAIRING_AGENTS, as_list, own_commands, process_name, running, write_atomic
from .hypr import OPTIONS, included as hypr_included, overridden, wanted
from . import monitor_rules
from .ownhypr import findings as own_hypr_findings
from .install import PORTALS_DIR, stale_links
from .lint import check_pill_folders, lint
from .memory import check_memory
from .paths import xdg, CONFIG_HOME, DATA_HOME, DRIFT_CACHE, DRIFT_CONFIG, HYPR, home_path, DRIFT_STATE, DRIFT_SETTINGS, HOME, LIVE, OFF_FILE, PARTS, REPO, RUNTIME_ERRORS, SYSTEMD, UNITS, USER_WIDGETS
from .registry import active_parts, needs_here, all_parts, off_by_condition, runs_qs, unit_text, defaults_of, install_map, installed, installed_parts, kit_files, linked, off_ids, part_files, read_defaults
from .declared import stored_problems
from .settings import (VERSIONS, checkout_level, declared_migrations, known_keys, load_store, newer_than_checkout, newest_good,
                       older_than_floor, pending_migrations, stamp_of, unread_keys, versions)
from .testing import daily_line, daily_on, daily_state, git_out, passed_before, work_tree
from . import deps, greeter
from .tools import check_fallback_units, check_tools


def check_drop_ins(folder=None):
    """The user's drop-in bar widgets (~/.config/drift/widgets) keep the pill rules lint holds the repo
    to (lint.lint_pill_text): they are this machine's, so doctor checks them, not lint."""
    folder = USER_WIDGETS if folder is None else folder
    if not folder.is_dir():
        return
    before = common.fails
    folders = sorted(d for d in folder.iterdir() if d.is_dir())
    # Their widget.json has the shape of schemas/widget.schema.json; the bar takes what it
    # can read and passes over the rest without a word.
    shape = schema.load("widget")
    missing = 0
    for d in folders:
        data, err = load_json(d / "widget.json")
        if data is None and (d / "widget.json").exists():
            # no-fix: the drop-in's own file
            report("FAIL", f"{rel(d / 'widget.json')}: {err}")
        elif data is not None and (wrong := schema.problems(data, shape)):
            # no-fix: the drop-in's own file
            report("FAIL", f"{rel(d / 'widget.json')} (schemas/widget.schema.json in the Drift repo): " + "; ".join(wrong))
        elif data is not None:
            for program in data.get("needs", []):
                if shutil.which(program) is None:
                    missing += 1
                    # no-fix: which package has it is not known here, and Drift installs nothing for a drop-in
                    report("WARN", f"drop-in {data.get('name', d.name)} ({rel(d)}) needs {program}, which is not installed")
    n = check_pill_folders(folders)
    if n and common.fails == before and not missing:
        report("ok", f"drop-ins: {n} pill files, text through BarText and a tone, no program missing")


def check_install(reg):
    """Every installed part is linked to this repo, completely (a real folder there would run
    code the repo doesn't have)."""
    before = common.fails
    for p in installed_parts(reg):
        for h, r in install_map(p).items():
            link = home_path(h)
            if linked(h, r):
                continue
            if link.is_symlink():
                report("FAIL", f"{rel(link)} points to {os.readlink(link)}, not to this repo's {r} (`drift install`)", fix=repair("drift", "install"))
            elif link.exists():
                report("FAIL", f"{rel(link)} is a real {'folder' if link.is_dir() else 'file'}, not a link to {r} (`drift install --replace`)", fix=repair("drift", "install", "--replace"))
            else:
                report("FAIL", f"{p['id']}: half installed, {rel(link)} missing (`drift install --parts {p['id']}`)", fix=repair("drift", "install", "--parts", p['id']))
    for l in stale_links():
        report("WARN", f"stale link {rel(l)} -> {os.readlink(l)} (`drift install` removes it)", fix=repair("drift", "install"))
    if common.fails == before:
        report("ok", f"install: {len(installed_parts(reg))} of {len(all_parts(reg))} parts linked from {REPO}")


def good_version_hint(folder=None):
    """What to do about a settings.json that does not parse: the newest kept version that does."""
    good = newest_good(folder)
    if good is None:
        return f"no good older version is kept ({rel(folder or VERSIONS)}), fix the file by hand"
    n, f, when = good
    return f"the newest good version is {n} from {time.strftime('%Y-%m-%d %H:%M', time.localtime(when))} ({rel(f)}): `drift settings restore {n}`"


def check_settings(reg):
    store = {}
    if DRIFT_SETTINGS.exists():
        store, problem = load_store(DRIFT_SETTINGS)
        if store is None:
            # no-fix: which earlier settings to restore is the user's choice (`drift settings restore`)
            report("FAIL", f"{rel(DRIFT_SETTINGS)} {problem}: every part keeps its last values; {good_version_hint()}")
            return
        migrations = declared_migrations(reg)
        newer = newer_than_checkout(store, migrations)
        too_old = older_than_floor(store)
        if newer:
            # no-fix: updating the checkout is the user's (`drift update`); its keys are no leftovers
            report("WARN", f"{rel(DRIFT_SETTINGS)} {newer} (`drift update`); keys this checkout does not read are not listed as leftovers")
        elif too_old:
            # no-fix: an older Drift's `drift migrate` has the steps this checkout lost
            report("FAIL", f"{rel(DRIFT_SETTINGS)} {too_old}")
        else:
            pending = pending_migrations(store, migrations)
            if pending:
                report("WARN", f"{rel(DRIFT_SETTINGS)}: old keys a part has renamed, moved or removed: {'; '.join(pending)} (`drift migrate`)", fix=repair("drift", "migrate"))
            outside = stored_problems(store, reg)
            if outside:
                # no-fix: the file is not rewritten; the user picks a value in Settings
                report("WARN", f"{rel(DRIFT_SETTINGS)}: a value Settings does not offer: {'; '.join(outside)} "
                               "(apply keeps the last valid one, the surfaces their default; pick one in Settings)")
            unread = unread_keys(store, known_keys(reg), migrations)
            if unread:
                # no-fix: prune removes settings; the user decides (`drift settings prune --dry-run`)
                report("WARN", f"{rel(DRIFT_SETTINGS)}: no part reads {', '.join(unread)} (leftover; `drift settings prune` removes it, `--dry-run` lists first)")
        report("ok", f"settings store: {rel(DRIFT_SETTINGS)} ({len([k for k in store if not k.startswith('$')])} stores, migrated to step {stamp_of(store)} of {checkout_level(migrations)}), "
                     f"written by the settings app; {len(versions())} older versions in {rel(VERSIONS)}")
    else:
        report("ok", "settings store: none yet, every part runs on its defaults (the settings app creates ~/.config/drift/settings.json)")
    if not DRIFT_CONFIG.is_dir():
        report("WARN", f"{rel(DRIFT_CONFIG)} is missing: running parts won't notice when the settings move there (`drift install` creates it)", fix=repair("drift", "install"))
    # A style or speed Settings does not offer: the declared WARN above (parts/style/part.json).
    ui = store.get("driftStyle", {})
    report("ok", f"Appearance: style {ui.get('style', 'pop')}, speed {ui.get('speed', 100)} %, cascade {ui.get('cascade', False)}")


def check_pending_update(repo=REPO):
    """An update whose steps did not all run (updates/pending.json for the version the checkout is at):
    the next `drift update` runs them again, `drift update --back` returns to where it came from."""
    from .update import STEP_TITLES, pending_data
    data = pending_data(repo)
    steps = data.get("steps") or []
    if steps:
        back = f", `drift update --back` returns to {data['from'][:10]}" if data.get("from") else ""
        # A step is {id, why, …} (was printed as a dict); its title as Settings shows it.
        names = [STEP_TITLES.get(s.get("id"), s.get("id", "?")) if isinstance(s, dict) else str(s) for s in steps]
        report("WARN", f"update not finished: {', '.join(names)} still to run (`drift update` runs them{back})", fix=repair("drift", "update"))


def calendar_events():
    return DRIFT_CACHE / "calendar/events.json"


def check_calendar(reg, today=None):
    """The calendar feed the bar's calendar widgets read: why today's last fetch failed
    (parts/calendar/drift-calendar writes it to events.json). Nothing when the bar wrote no
    file today: no widget that needs the feed is in the bar."""
    if not any(p["id"] == "calendar" for p in active_parts(reg)):
        return
    data, _ = load_json(calendar_events())
    if not isinstance(data, dict) or data.get("day") != (today or time.strftime("%Y-%m-%d")):
        return
    fetched = str(data.get("fetched") or "")[:16].replace("T", " ")
    if data.get("error"):
        kept = f"; the events shown are from {fetched} UTC" if fetched else ""
        # no-fix: the feed's side (network, account)
        report("WARN", f"calendar feed: the last fetch failed: {data['error']}{kept} (drift · Calendar)")
    else:
        report("ok", f"calendar feed: {len(data.get('events') or [])} events, fetched {fetched} UTC")


INOTIFY_LIMIT = Path("/proc/sys/fs/inotify/max_user_instances")


def check_inotify(path=INOTIFY_LIMIT):
    """Every Quickshell surface, the settings app and `drift test` hold inotify instances; at the
    default of 128 the live-read watches fail without a message."""
    try:
        n = int(path.read_text())
    except (OSError, ValueError):
        return
    if n < 512:
        report("WARN", f"fs.inotify.max_user_instances is {n}: file watches fail once Drift's surfaces and a test run share them. Set 1024 (`drift setup`)", fix=repair("drift", "setup", "--yes", root=True))
    else:
        report("ok", f"inotify: max_user_instances {n}")


def check_off(reg):
    """Parts switched off here (~/.config/drift/off): skipped by the service, shortcut and reload
    checks, but they must stay off after a login."""
    off = off_ids()
    if not off:
        return
    parts = {p["id"]: p for p in all_parts(reg)}
    bad = [i for i in off if not parts.get(i, {}).get("optional")]
    if bad:
        # no-fix: the user's off file; the entries are ignored
        report("WARN", f"{rel(OFF_FILE)}: {', '.join(bad)} can't be switched off (unknown or not optional); ignored")
    for i in off:
        p = parts.get(i, {})
        if LIVE and p.get("optional") and p.get("service") and installed(p):
            state = run(["systemctl", "--user", "is-enabled", p["service"]])[1].strip()
            if state == "enabled":
                report("WARN", f"{i} is switched off but {p['service']} is enabled: it starts at the next login (`drift parts off {i}`)", fix=repair("drift", "parts", "off", i))
    report("ok", "switched off on this machine: " + ", ".join(i for i in off if i not in bad))


# Programs doctor reports missing on its own, with what they mean there (check_session, check_lock);
# their version is checked here with the rest.
OWN_PROGRAM_CHECKS = {"hypridle", "hyprlock"}


def bar_items(reg, store):
    """The items of the Drift bar's layout (driftBar left/center/right, its defaults.js where unset)."""
    bar = next((p for p in all_parts(reg) if p.get("store") == "driftBar"), None)
    conf = {**((read_defaults(defaults_of(bar))[0] or {}) if bar else {}), **(store.get("driftBar") or {})}
    return {i for k in ("leftItems", "centerItems", "rightItems") for i in as_list(conf.get(k)) if isinstance(i, str)}


def check_needs(reg, store=None):
    """The programs the parts that are on here need (their part.json `needs`) are installed: a
    part not switched off, a bar widget only while it is in the bar."""
    if store is None:
        store = load_store(DRIFT_SETTINGS)[0] or {}
    on_bar = bar_items(reg, store)
    parts = [p for p in active_parts(reg) if (p["kind"] != "widget" or p["id"] in on_bar) and needs_here(p, store)]
    need = deps.needed_by(parts)
    ids = set(need)
    miss = deps.missing(ids - OWN_PROGRAM_CHECKS)
    for e in miss:
        report("WARN", f"{e['id']} not installed ({deps.hint([e['id']])}): {e['without']} (needed by {', '.join(need[e['id']])})", fix=repair("drift", "deps", "--install"))
    old = deps.outdated(ids)
    for e, v in old:
        # no-fix: a build by hand (`drift deps` prints it)
        report("WARN", f"{e['id']} {v} is older than the {e['minVersion']['min']} Drift is written for: something of it may not work (`drift deps` prints how to build it)")
    behind = deps.behind_recipe(deps.distro()[0], ids)
    for e, here, want in behind:
        # no-fix: a build by hand (`drift deps` prints it)
        report("WARN", f"{e['id']} {here} here, the recipe builds {want} (`drift deps --build {e['id']}`)")
    if not miss and not old:
        report("ok", f"programs: the {len(ids)} the parts that are on here need are installed")


# The bus names the desktop leans on, with what each one is: a name nobody owns and nothing can
# start (not even by activation) means the portal or the keyring is not installed or not enabled.
BUS_NAMES = (
    ("org.freedesktop.impl.portal.desktop.hyprland", "xdg-desktop-portal-hyprland", "no screen sharing, no screenshot portal"),
    ("org.freedesktop.impl.portal.desktop.gtk", "xdg-desktop-portal-gtk", "no file dialogs from sandboxed or portal-using apps"),
    ("org.freedesktop.secrets", "a secret service (gnome-keyring)", "apps lose their sign-ins at every restart"),
)


def bus_names(listing=None):
    """The names of the session bus, owned or activatable (`busctl --user list`); None when it can't be asked."""
    if listing is None:
        code, listing = run(["busctl", "--user", "list", "--no-legend"], 10)
        if code != 0:
            return None
    return {l.split()[0] for l in listing.splitlines() if l.split()}


def check_portals(names=None, folder=None):
    """The portals and the secret service exist on the session bus, and a portal configuration says
    which one answers what (`drift install` writes it where there is none)."""
    names = bus_names() if names is None else names
    folder = home_path(PORTALS_DIR) if folder is None else folder
    before = common.warns
    if names is not None:
        for name, what, without in BUS_NAMES:
            if name not in names:
                report("WARN", f"{name} is not on the session bus: {what} is not installed or not enabled, {without} (`drift deps`)", fix=repair("drift", "deps", "--install"))
    if not (folder.is_dir() and any(folder.glob("*portals.conf"))):
        report("WARN", f"no portal configuration in {rel(folder)}: portals of other desktops compete for file dialogs and screen sharing (`drift install` writes one)", fix=repair("drift", "install"))
    if common.warns == before:
        report("ok", "portals and secret service are on the session bus, a portal configuration is there")


KEYRING_DEFAULT = "/org/freedesktop/secrets/aliases/default"


def keyring_locked(names=None, ask=None):
    """True/False for the default collection of the secret service (its `Locked` property, no secret
    is read); None when there is no answer (no service, no default collection, no bus)."""
    names = bus_names() if names is None else names
    if names is None or "org.freedesktop.secrets" not in names:
        return None
    code, out = (ask or run)(["busctl", "--user", "get-property", "org.freedesktop.secrets", KEYRING_DEFAULT,
                              "org.freedesktop.Secret.Collection", "Locked"], 10)
    if code != 0:
        return None
    return out.split()[-1:] == ["true"]


def session_age():
    """Seconds since drift-session.target came up; None when unknown."""
    code, out = run(["systemctl", "--user", "show", "-p", "ActiveEnterTimestampMonotonic", "--value", "drift-session.target"], 10)
    try:
        started = int(out.strip()) / 1e6
        return float(Path("/proc/uptime").read_text().split()[0]) - started if started else None
    except (ValueError, OSError):
        return None


def check_keyring(locked=None, age=None):
    """The login keyring is unlocked a minute after login. With autologin no password is typed, so
    pam_gnome_keyring unlocks nothing (parts/session/README.md#keyring-and-autologin)."""
    locked = keyring_locked() if locked is None else locked
    if locked is None:
        return
    age = session_age() if age is None else age
    if locked and (age is None or age > 60):
        # no-fix: needs the user's password
        report("WARN", "the default keyring is locked: the first app that stores a secret asks for its password, sign-ins are lost (autologin types none; parts/session/README.md#keyring-and-autologin)")
    elif not locked:
        report("ok", "the default keyring is unlocked")


# The SSH agents a session may have, by the socket hypr/drift/env.lua prefers, in its order.
SSH_AGENTS = (("gcr/ssh", "the keyring's (gcr-ssh-agent; passphrases through gcr-prompter)"),
              ("openssh_agent", "OpenSSH's (ssh-agent.socket)"),
              ("gnupg/S.gpg-agent.ssh", "GnuPG's (gpg-agent-ssh.socket)"))


def check_ssh_agent(sock=None, ask=None):
    """Which SSH agent answers on $SSH_AUTH_SOCK (`ssh-add -l`: 0 keys listed, 1 none loaded, 2 no
    agent); WARN when none does: ssh and git then ask for a key's passphrase every time, or fail."""
    sock = os.environ.get("SSH_AUTH_SOCK", "") if sock is None else sock
    if not sock:
        # no-fix: the session's environment (parts/session/README.md)
        report("WARN", "no SSH agent: SSH_AUTH_SOCK is not set, ssh asks for a key's passphrase every time (parts/session/README.md#password-prompts)")
        return
    code, _ = (ask or run)(["ssh-add", "-l"], 10)
    name = next((n for tail, n in SSH_AGENTS if sock.endswith("/" + tail)), sock)
    if code in (0, 1):
        report("ok", f"SSH agent: {name} answers")
    else:
        # no-fix: the session's environment (parts/session/README.md)
        report("WARN", f"SSH agent: {name} does not answer on {sock}: ssh asks for a key's passphrase every time (parts/session/README.md#password-prompts)")


def check_unit_dropins(units=None, repo_units=None):
    """A drop-in of a Drift unit that does not come from the repo changes what the unit runs without
    the repo knowing (Qt platform theme drop-ins an older shell left in drift-dock and drift-launcher)."""
    units = UNITS if units is None else units
    repo_units = SYSTEMD if repo_units is None else repo_units
    foreign = []
    for folder in sorted(units.glob("drift-*.service.d")):
        for conf in sorted(folder.glob("*.conf")):
            if not (conf.is_symlink() and conf.resolve().is_relative_to(repo_units.resolve())):
                foreign.append(f"{folder.name}/{conf.name}")
    if foreign:
        # no-fix: the user's own files
        report("WARN", "unit drop-ins that are not Drift's own: " + ", ".join(foreign) + ": they change what the unit runs; if you still want one, "
                       "put it in the repo's systemd/<unit>.service.d/, else remove it")
    else:
        report("ok", "no unit drop-ins besides the repo's")


def journal(unit, since_unit_start=True):
    cmd = ["journalctl", "--user", "-u", unit, "-b", "--no-pager", "-o", "cat"]
    if since_unit_start:
        # Start of activation, not "active": a unit can log load errors before it counts as active.
        code, ts = run(["systemctl", "--user", "show", unit, "-p", "InactiveExitTimestamp", "--value"])
        ts = ts.strip()
        if ts and ts != "n/a":
            cmd += ["--since", " ".join(ts.split()[1:3])]
    return re.sub(r"\x1b\[[0-9;]*m", "", run(cmd, 30)[1])


def last_loaded(unit):
    """Epoch of the unit's last 'Configuration Loaded' this boot (Quickshell surfaces)."""
    code, out = run(["journalctl", "--user", "-u", unit, "-b", "--no-pager", "-o", "short-unix", "-g", "Configuration Loaded"], 30)
    stamps = [l.split()[0] for l in out.splitlines() if "Configuration Loaded" in l]
    try:
        return float(stamps[-1]) if stamps else 0.0
    except ValueError:
        return 0.0


def check_services(reg):
    # Parts started on demand (the settings window) are checked only while they run.
    idle = [p for p in active_parts(reg) if p.get("onDemand") and p.get("service") and run(["systemctl", "--user", "is-active", p["service"]])[1].strip() != "active"]
    if idle:
        report("ok", "on demand, not running now: " + ", ".join(p["service"] for p in idle))
    resting = idle
    units = [p["service"] for p in active_parts(reg) if p.get("service") and p not in resting]
    units += [u for p in active_parts(reg) for u in p.get("units", [])]
    for s in units:
        active = run(["systemctl", "--user", "is-active", s])[1].strip()
        if active != "active" and off_by_condition(unit_text(s)):
            report("ok", f"service {s}: off (switched off on its page: its start condition does not hold)")
            continue
        code, out = run(["systemctl", "--user", "is-enabled", s])
        if active != "active" and out.strip() in ("disabled", "linked"):
            # Switched off on purpose (Settings → Autostart) or never enabled.
            report("WARN", f"service {s} is switched off (`systemctl --user enable --now {s}`, or Settings → Autostart)", fix=repair("systemctl", "--user", "enable", "--now", s))
            continue
        if active == "failed":
            continue  # check_failed_units says how
        if active != "active" and run(["systemctl", "--user", "show", "-p", "ConditionResult", "--value", s])[1].strip() == "no":
            # Its Condition*= does not hold here (drift-heal without the NVIDIA driver).
            report("ok", f"service {s}: not needed on this machine (its unit's condition)")
            continue
        if active != "active" and run(["systemctl", "--user", "show", "-p", "Result", "--value", s])[1].strip() == "exec-condition":
            # Its ExecCondition= said no: drift-playerctld while one D-Bus started runs already.
            report("ok", f"service {s}: not started, another one does its work (its unit's ExecCondition)")
            continue
        if active != "active":
            report("FAIL", f"service {s}: {active}", fix=repair("systemctl", "--user", "restart", s))
        if out.strip() not in ("enabled", "static", "linked", "linked-runtime"):
            report("WARN", f"service {s} is {out.strip()} (won't start at login)", fix=repair("systemctl", "--user", "enable", s))
    report("ok", "services checked: " + ", ".join(units))
    # A drift-* unit whose file is gone (renamed or removed in the repo) keeps running until logout.
    out = run(["systemctl", "--user", "list-units", "drift-*", "--all", "--plain", "--no-legend"])[1]
    for line in out.splitlines():
        f = line.split()
        if len(f) >= 3 and f[1] == "not-found" and f[2] == "active":
            report("WARN", f"{f[0]} is still active but its unit file is gone: `systemctl --user stop {f[0]}`", fix=repair("systemctl", "--user", "stop", f[0]))

    # A unit that starts its Quickshell only while it shows something has no loaded config to look
    # for most of the time.
    # A surface without a service of its own (the login screen, run by greetd under cage) has no journal here.
    for p in [p for p in active_parts(reg) if p.get("qs") and p.get("service") and p not in resting and runs_qs(unit_text(p["service"]))]:
        unit = p["service"]
        if run(["systemctl", "--user", "show", "-p", "ConditionResult,ActiveState", "--value", unit])[1].split() == ["inactive", "no"]:
            continue  # it never started here (no Hyprland session): no log to read
        log = journal(unit)
        last_ok = log.rfind("Configuration Loaded")
        last_bad = log.rfind("Failed to load configuration")
        if last_bad > last_ok:
            cause = [l.strip() for l in log[last_bad:].splitlines() if "caused by" in l][:3]
            # no-fix: the cause is in the code (the lines it names)
            report("FAIL", f"{unit}: last (hot) reload FAILED — the running copy is older than the files and the next start breaks: " + " | ".join(cause))
        elif last_ok < 0:
            # no-fix: a note from the log
            report("WARN", f"{unit}: no 'Configuration Loaded' in this boot's log")
        errs = [l for l in log[max(last_ok, 0):].splitlines() if re.search(RUNTIME_ERRORS, l)]
        if errs:
            # no-fix: errors in the code
            report("WARN", f"{unit}: {len(errs)} runtime error(s) since last load, e.g. {errs[-1].strip()[:160]}")
        # Kit files reach a surface through links; Quickshell's watch often misses their changes.
        loaded_at = last_loaded(unit)
        if loaded_at:
            files = [f for f in part_files(p, (".qml", ".js")) + kit_files(("motion", "qs")) if f.stat().st_mtime > loaded_at + 1]
            if files:
                report("WARN", f"{unit} runs older code than on disk ({', '.join(f.name for f in files[:4])}): `drift reload {p['id']}`", fix=repair("drift", "reload", p['id']))
        # A qmldir changed after the process started: its new types reach it only by a restart.
        changed = new_qmldirs(p["qs"], started_at(unit))
        if changed:
            report("WARN", f"{unit} started before {changed[0].relative_to(REPO)} changed: its new types load only in a new process: `drift reload {p['id']}`", fix=repair("drift", "reload", p['id']))
        if re.search(r"built against Qt [\d.]+ .*but", log) or "was built against" in log:
            # no-fix: a rebuild of Quickshell by hand
            report("WARN", f"{unit}: Quickshell/Qt version mismatch — rebuild quickshell if things crash")


def check_failed_units(listing=None):
    """A Drift unit that gave up restarting (5 starts in 60 s) stays `failed`: drift-failed@ told
    the user once, doctor says it until the unit runs again. `listing`: list-units' text."""
    if listing is None:
        listing = run(["systemctl", "--user", "list-units", "drift-*", "cliphist.service", "--state=failed",
                       "--all", "--plain", "--no-legend"])[1]
    units = [f[0] for f in map(str.split, listing.splitlines()) if f and not f[0].startswith("drift-failed@")]
    for u in units:
        report("FAIL", f"{u} has failed and systemd does not restart it again: `drift logs {u}` says why; "
                       f"`systemctl --user reset-failed {u} && systemctl --user restart {u}` tries again", fix=repair("sh", "-c", f"systemctl --user reset-failed {u} && systemctl --user restart {u}"))
    if not units:
        report("ok", "no Drift unit has failed")


def check_heal(reg):
    """drift-heal is the only thing that brings a surface back after a GPU reset; say what it did."""
    if not any(p["kind"] == "core" for p in installed_parts(reg)):
        return
    code, out = run(["systemctl", "--user", "is-active", "drift-heal"])
    if out.strip() != "active":
        return  # check_services FAILs it, or its condition (the NVIDIA driver) does not hold here
    units = {f"{p['service']}.service" for p in installed_parts(reg) if p.get("service")}
    done = [u for u in re.findall(r"(drift-[\w-]+\.service) lost its GPU context", journal("drift-heal", since_unit_start=False)) if u in units]
    if done:
        counts = {u: done.count(u) for u in dict.fromkeys(done)}
        # no-fix: a note about this boot
        report("WARN", "drift-heal restarted after a GPU context loss this boot: " + ", ".join(f"{u} {n}x" for u, n in counts.items()))
    else:
        report("ok", "drift-heal watches the drift-* units for lost GPU contexts (no restart needed this boot)")


def check_hypr_module(reg):
    """Drift's keys, rules and autostart come from hypr/drift.lua; installed but not included, none
    of them exist. With the Drift bar that is a broken desktop, on a few parts only a hint."""
    if not (HYPR / "hyprland.lua").is_file():
        if (HYPR / "hyprland.conf").is_file():
            # no-fix: the user's own Hyprland config; `drift setup` asks before it writes the new one
            report("FAIL", f"{rel(HYPR / 'hyprland.conf')} is the old config format, which can't load Drift: no Drift keys, rules or autostart (`drift setup` in a terminal writes hyprland.lua next to it)")
        return
    if hypr_included():
        report("ok", "Drift's Hyprland module is included (keys, rules, autostart)")
        return
    full = any(p["id"] == "bar" for p in installed_parts(reg))
    report("FAIL" if full else "WARN", "Drift's Hyprland module is not included: no Drift keys, rules or autostart (add `require(\"drift\")` to hyprland.lua, before your own binds)")


def search_path():
    """Where systemd finds a unit's program given by name: its compiled-in path (`systemd-path
    search-binaries-default`, the admin's bin dir before the distro's on Arch and Ubuntu alike), not
    the user's PATH. DRIFT_SEARCH_PATH points tests elsewhere."""
    if "DRIFT_SEARCH_PATH" in os.environ:
        return os.environ["DRIFT_SEARCH_PATH"]
    code, out = run(["systemd-path", "search-binaries-default"])
    return out.strip() if code == 0 else ""


def resolve(cmd, path):
    """The file an ExecStart= command starts: %h expanded, a bare name looked up in `path` (None: none)."""
    cmd = cmd.replace("%h", str(HOME))
    if "/" in cmd:
        return Path(cmd) if os.access(cmd, os.X_OK) else None
    found = shutil.which(cmd, path=path)
    return Path(found) if found else None


def unit_programs(unit):
    """The programs a unit file's ExecStart= lines run, without systemd's -@:+! prefixes."""
    progs = []
    for line in unit.read_text().splitlines():
        if line.startswith("ExecStart="):
            words = line.partition("=")[2].split()
            if words:
                progs.append(words[0].lstrip("-@:+!"))
    return progs


def check_unit_programs():
    """Drift's units name their programs (qs, hypridle, …) without a path, so a package and a build
    from source both work; systemd must still find each one where it looks."""
    path = search_path()
    links = sorted(l for l in UNITS.glob("*.service") if l.exists() and l.is_symlink() and l.resolve().parent == REPO / "systemd")
    before = common.fails
    for link in links:
        for prog in unit_programs(link):
            if not resolve(prog, path):
                where = f"where systemd looks ({path})" if "/" not in prog else "there"
                report("FAIL", f"{link.name}: {prog} not found {where}, the unit can't start (`drift deps`)", fix=repair("drift", "deps", "--install"))
    if links and common.fails == before:
        report("ok", f"every linked Drift unit finds its program ({len(links)} units)")


def check_session_units():
    """The units of the login session: drift-session.target, which drift-session starts and
    which brings up graphical-session.target, linked from the repo; the hand-made
    hyprland-session.target from before Drift unused."""
    before = common.fails
    target = UNITS / "drift-session.target"
    if not target.exists():
        report("FAIL", f"{rel(target)} is missing: drift-session starts no graphical session, the next login has no bar, dock or launcher (`drift install`)", fix=repair("drift", "install"))
    elif target.resolve() != (SYSTEMD / target.name).resolve():
        report("FAIL", f"{rel(target)} is not the repo's systemd/{target.name}: the next login may start no graphical session (`drift install --replace`)", fix=repair("drift", "install", "--replace"))
    old = UNITS / "hyprland-session.target"
    if old.exists() and not old.resolve().is_relative_to(REPO.resolve()):
        wants = UNITS / "hyprland-session.target.wants"
        hangs = sorted(l.name for l in wants.iterdir()) if wants.is_dir() else []
        # no-fix: a file of the user's
        report("WARN", f"{rel(old)} is not Drift's and nothing starts it any more (drift-session.target brings up the graphical session): "
                       + (f"move {', '.join(hangs)} to graphical-session.target, then remove it" if hangs else f"remove it (`rm {old}`)"))
    if common.fails == before:
        report("ok", "session units: drift-session.target from the repo")


def session_files():
    """The login session "Hyprland (Drift)", installed by hand outside $HOME: repo file -> where the
    greeter (wayland-sessions/ in the XDG data dirs) and the login PATH find it, None where missing."""
    data = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"  # the XDG spec's default
    desktop = next((p for p in (Path(d) / "wayland-sessions/hyprland-drift.desktop" for d in data.split(":") if d) if p.exists()), None)
    wrapper = resolve("start-hyprland-drift", ":".join(x for x in (search_path(), os.environ.get("PATH", "")) if x))
    return {"session/hyprland-drift.desktop": desktop, "session/start-hyprland-drift": wrapper}


ICON = REPO / "docs/media/logo/drift.svg"


def icon_dirs():
    """Where icon themes are looked up (freedesktop icon theme spec): ~/.icons, then icons/ in
    $XDG_DATA_HOME and the XDG data dirs."""
    data = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"  # the XDG spec's default
    return [HOME / ".icons"] + [Path(d) / "icons" for d in [str(DATA_HOME)] + data.split(":") if d]


def check_icon(dirs=None, icon=ICON):
    """Drift's icon `drift` (docs/media/logo/drift.svg, linked into hicolor by `drift install`): the
    settings app shows it in the dock, launcher and switcher, Drift's own notifications carry it. The
    first one the icon theme finds must be this repo's."""
    found = next((f for d in (icon_dirs() if dirs is None else dirs) for f in sorted(d.glob("hicolor/*/apps/drift.*"))), None)
    if found is None:
        report("FAIL", "Drift's icon is not installed: Settings in the dock and launcher and Drift's notifications show none (`drift install`)", fix=repair("drift", "install"))
    elif found.resolve() != icon.resolve():
        # no-fix: another icon theme's file
        report("WARN", f"{rel(found)} comes before Drift's own icon: the dock and notifications show it instead of {rel(icon)}")
    else:
        report("ok", f"icon: {rel(found)} (Settings in the dock and launcher, Drift's notifications)")


def check_session():
    """The optional login session "Hyprland (Drift)": its files as in the repo where they are
    installed, hyprland.lua starting drift-session, the tools it runs."""
    files = session_files()
    desktop, wrapper = files.values()
    if not desktop and not wrapper:
        report("ok", "login session \"Hyprland (Drift)\" not installed: optional, plain \"Hyprland\" starts the same session (parts/session/README.md)")
        return
    before = common.fails
    if not desktop:  # harmless: the wrapper alone is never started
        report("WARN", f"start-hyprland-drift is installed without hyprland-drift.desktop: the login screen doesn't list \"Hyprland (Drift)\" "
                       f"(`sudo install -Dm 644 session/hyprland-drift.desktop {wrapper.parents[1] / 'share/wayland-sessions'}/`)", fix=repair("drift", "setup", "--yes", root=True))
    if not wrapper:  # the entry is listed and starts nothing
        report("FAIL", f"start-hyprland-drift is not on PATH: the login screen can't start \"Hyprland (Drift)\" "
                       f"(`sudo install -m 755 session/start-hyprland-drift {desktop.parents[2] / 'bin'}/`)", fix=repair("drift", "setup", "--yes", root=True))
    for r, p in files.items():
        if p and p.read_bytes() != (REPO / r).read_bytes():
            report("WARN", f"{p} differs from the repo's {r}: install it again", fix=repair("drift", "setup", "--yes", root=True))
    lua = HYPR / "hyprland.lua"
    if lua.is_file() and not hypr_included() and "drift-session" not in lua.read_text():
        # no-fix: the user's hyprland.lua (`drift setup` asks before it adds the line)
        report("FAIL", f"{rel(lua)} neither includes Drift's module nor runs drift-session: \"Hyprland (Drift)\" starts without Drift's bar, wallpaper and idle")
    fix = deps.hint(["hypridle"])
    if fix:
        report("WARN", f"hypridle not installed ({fix}): no screen off, suspend or lock in the Drift session", fix=repair("drift", "deps", "--install"))
    if common.fails == before:
        report("ok", "login session \"Hyprland (Drift)\" installed")


def greetd_programs(command):
    """The programs a greetd session command runs: its first word (past `env` and VAR=…) and what a
    greeter is told to start with --cmd / -c ("tuigreet --cmd 'start-hyprland-drift'")."""
    try:
        words = shlex.split(command)
    except ValueError:
        return []
    while words and (words[0] == "env" or "=" in words[0]):
        words.pop(0)
    progs = words[:1]
    for i, w in enumerate(words[:-1]):
        if w in ("--cmd", "-c") and words[i + 1].split():
            progs.append(words[i + 1].split()[0])
    return progs


def check_greetd(path=Path("/etc/greetd/config.toml")):
    """greetd's login: every session command's program exists (a broken one means no login,
    parts/session/README.md#login-screen). Silent where greetd is not the login manager."""
    if not path.is_file():
        return
    try:
        conf = tomllib.loads(path.read_text())
    except (OSError, ValueError) as e:
        # no-fix: greetd's system config
        report("FAIL", f"{path} does not parse ({e}): greetd can't start the login screen")
        return
    before = common.fails
    for key in ("default_session", "initial_session"):
        command = (conf.get(key) or {}).get("command")
        if not command:
            if key == "default_session":
                # no-fix: greetd's system config
                report("FAIL", f"{path} has no default_session command: greetd shows no login screen")
            continue
        for prog in greetd_programs(command):
            if not resolve(prog, search_path()):
                # no-fix: greetd's system config
                report("FAIL", f"{path} [{key}] runs {prog}, which is not found: no login (parts/session/README.md#login-screen)")
    if common.fails == before:
        report("ok", "greetd's login commands find their programs")


def check_wallpaper(query=None):
    """Outputs awww lists with no picture (black: a monitor that came up after the picture was set).
    drift-wallpaper fills them within seconds; one that stays black means it is not running."""
    if query is None:
        code, query = run(["awww", "query"], 5)
        if code != 0:
            return
    black = [m.group(1) for m in re.finditer(r"^: ?([^:]+):.*currently displaying: color:", query, re.M)]
    if black:
        names = ", ".join(black)
        # no-fix: drift-wallpaper does it on its next wake
        report("WARN", f"wallpaper: {names} show no picture; drift-wallpaper puts it there on its next wake (`systemctl --user status drift-wallpaper`)")


def check_display_rules(monitors=None):
    """Monitor rules in another file of the Hyprland config that loads after Drift's monitors.lua
    win over it, so a change kept in Displays goes back at the next reload. A rule that may not run
    (under an `if`, in a callback) is left out: whether it wins depends on the user's code, and where
    it does, that is its point (the Displays page names it while it is in effect). `monitors`:
    Hyprland's list, asked when None."""
    if monitors is None:
        code, out = run(["hyprctl", "-j", "monitors", "all"], 5)
        try:
            monitors = json.loads(out) if code == 0 else None
        except ValueError:
            monitors = None
    if not monitors:
        return
    # The folder read now, not at import (HYPR): the test points XDG_CONFIG_HOME elsewhere for this call.
    later = monitor_rules.overrides(monitors, xdg("XDG_CONFIG_HOME", ".config") / "hypr")
    files = {}
    for m in monitors:
        o = later.get(monitor_rules.description(m))
        if o and not o["maybe"]:
            files.setdefault(o["path"], []).append(m.get("model") or m["name"])
    if not files:
        report("ok", "Displays: no later file of the Hyprland config overrides its saved monitor rules")
        return
    named = "; ".join(f"{path} sets {', '.join(names)}" for path, names in files.items())
    # no-fix: rules in the user's own Hyprland config
    report("WARN", f"Displays: {named} after Drift's monitors.lua and wins, so a change kept in Displays goes back at the next reload (move those rules into ~/.config/hypr/monitors.lua)")


# The Hyprland versions Drift's module is tried on (deps.json builds 0.57.2). The Lua API still changes between versions and the tests run against a stand-in
# (tests/unit/hypr_mock.lua), so another version may break what they pass.
HYPR_TESTED = ((0, 56), (0, 57))


def hyprctl_json(*args):
    code, out = run(["hyprctl", "-j", *args], 5)
    try:
        return json.loads(out) if code == 0 else None
    except ValueError:
        return None


def check_hyprland(errors=None, version=None):
    """Hyprland's own word on its config: an error (`hyprctl configerrors`) means a part of it did
    not run; a version outside HYPR_TESTED gets a WARN. `errors`, `version`: the answers of
    `hyprctl -j configerrors` and `-j version`, asked when None; no Hyprland to ask, nothing said."""
    errors = hyprctl_json("configerrors") if errors is None else errors
    version = hyprctl_json("version") if version is None else version
    if isinstance(errors, list):
        # One entry a line: a Lua error is "require(…): error loading module …" and then its cause.
        text = " ".join(e.strip() for e in errors if isinstance(e, str) and e.strip())
        if text:
            text = text if len(text) <= 300 else text[:140] + " … " + text[-150:]
            # no-fix: the errors are in the config
            report("FAIL", f"Hyprland config errors: {text}. Part of the config did not run: `hyprctl configerrors`")
        else:
            report("ok", "Hyprland reports no config errors")
    if isinstance(version, dict):
        found = re.match(r"v?(\d+)\.(\d+)", str(version.get("version") or version.get("tag") or ""))
        if found and tuple(map(int, found.groups())) not in HYPR_TESTED:
            tested = " and ".join(f"{a}.{b}" for a, b in HYPR_TESTED)
            # no-fix: another Hyprland build
            report("WARN", f"Hyprland {found.group(0).lstrip('v')} runs here; Drift's module is tested on {tested}: keys, rules or autostart may not work")


# The parts whose apply.py writes Hyprland options (hl.config), in the order look.lua loads them.
OPTION_PARTS = ("hypr", "input")


def drift_options(store, config_dir=None):
    """What Drift's Hyprland files should hold for this store: ({file: text}, {option: value}),
    read from each part's generate(), the tables it hands to hl.config caught on the way."""
    texts, configs = {}, []
    for pid in OPTION_PARTS:
        mod = load(f"drift_apply_{pid}", PARTS / pid / "apply.py")
        defaults, _ = read_defaults(PARTS / pid / "defaults.js")
        part = load_json(PARTS / pid / "part.json")[0]
        c = shared(mod, store, values(part["store"], mod.LIMITS, store.get(part["store"], {}), defaults))

        def catch(v):
            if isinstance(v, dict):  # hl.config's table (lua() recurses on its own, not through here)
                configs.append(v)
            return lua(v)
        texts[(config_dir or DRIFT_CONFIG) / mod.FILE] = generated(mod, c, catch)[DRIFT_CONFIG / mod.FILE]
    return texts, wanted(configs)


def hypr_getoption(option):
    code, out = run(["hyprctl", "-j", "getoption", option], 5)
    try:
        return json.loads(out) if code == 0 else None
    except ValueError:
        return None


def option_overrides(store=None, getoption=None, config_dir=None):
    """(Drift's files older than the store, {option: Drift's value}, [(option, Drift's value,
    Hyprland's value)] that differ, None without a Hyprland to ask); None without a settings file."""
    store = read_store() if store is None else store
    if store is None:
        return None
    texts, want = drift_options(store, config_dir)
    old = [f for f, t in texts.items() if not f.is_file() or f.read_text() != t]
    if old:
        return old, want, None
    getoption = getoption or hypr_getoption
    if getoption("general:gaps_in") is None:
        return [], want, None
    return [], want, overridden(want, getoption)


def overrides_list(store=None, getoption=None, config_dir=None):
    """For the settings pages (`drift settings overrides`): [{store, key, option, value}], one
    per row whose option a later file of the Hyprland config sets again, `value` what Hyprland runs.
    Empty while Drift's files are old (Hyprland then runs other values for another reason) or no
    Hyprland answers."""
    found = option_overrides(store, getoption, config_dir)
    if not found or found[2] is None:
        return []
    show = lambda v: " ".join(map(str, v)) if isinstance(v, list) else "empty" if v == "" else str(v).lower() if isinstance(v, bool) else str(v)
    return [{"store": OPTIONS[o][0], "key": k, "option": o, "value": show(got)}
            for o, _, got in found[2] for k in OPTIONS[o][1].split(" / ")]


def overrides_cmd(as_json):
    found = overrides_list()
    if as_json:
        print(json.dumps(found))
    for f in [] if as_json else found:
        print(f"{f['store']}.{f['key']}: your Hyprland config sets {f['option']} to {f['value']}")
    return 0


def check_option_overrides(store=None, getoption=None, config_dir=None):
    """A later file of the Hyprland config (custom.lua) that sets an option Drift writes wins: the
    settings page shows Drift's value, Hyprland runs the other. Compared with `hyprctl getoption`
    (`getoption(option)`: its parsed answer) while Drift's files are as the store says; an old file
    is a `drift apply` away, not an override. The cursor's environment (hl.env) is not an option."""
    found = option_overrides(store, getoption, config_dir)
    if found is None:
        return
    old, want, diff = found
    if old:
        report("WARN", f"{', '.join(rel(f) for f in old)} missing or older than the settings: Hyprland runs other values than Settings shows (`drift apply`)", fix=repair("drift", "apply", "--reload"))
        return
    if diff is None:
        return  # no Hyprland to ask
    if not diff:
        report("ok", f"Hyprland runs the {len(want)} options Drift sets (Windows, Keyboard & Mouse)")
        return
    show = lambda v: " ".join(map(str, v)) if isinstance(v, list) else "unset" if v == "" else json.dumps(v)
    named = "; ".join(f"{o} is {show(got)}, Drift's {'.'.join(OPTIONS[o])} says {show(v)}" for o, v, got in diff)
    # no-fix: a line in the user's own Hyprland config
    report("WARN", f"Hyprland options set again after Drift (custom.lua or another later file wins over Settings): {named}. Set it in Settings and remove the line from your config")


def check_own_hypr(hypr=None, module=None):
    """The user's own Hyprland files (hyprland.lua and what it requires, Drift's module left out)
    doing again what Drift does: autostart, placing windows, Drift's keys. Read as text, never run."""
    hypr = hypr or HYPR
    if not (hypr / "hyprland.lua").is_file():
        return
    found = own_hypr_findings(hypr, module or REPO / "hypr/drift")

    def at(items):  # "~/.config/hypr/custom.lua line 40 (code), 46 (ghostty)"
        files = {}
        for f, line, what in items:
            files.setdefault(f, []).append(f"{line}" + (f" ({what})" if what else ""))
        return "; ".join(f"{rel(f)} line {', '.join(lines)}" for f, lines in files.items())
    if found["autostart"]:
        # no-fix: the user's own Hyprland config
        report("WARN", f"Your Hyprland config starts apps at login (hyprland.start): {at(found['autostart'])}. Settings → Autostart starts them too, after notifications, network or tray are up: add them there and remove the lines")
    if found["moves"]:
        # no-fix: the user's own Hyprland config
        report("WARN", f"Your Hyprland config moves windows as they open (window.open): {at(found['moves'])}. Settings → Autostart → \"Open on workspace\" places an app's first window after login: use that and remove the handler")
    if found["keys"]:
        # no-fix: the user's own Hyprland config
        report("WARN", f"Your Hyprland config binds keys Drift binds, so both run: {at(found['keys'])}. hl.unbind the key first (after require(\"drift\")) or pick another one")
    if not any(found.values()):
        report("ok", "Your own Hyprland files leave autostart, window placing and Drift's keys to Drift")


# The variables hypr/drift/env.lua sets with hl.env; a value the session started with wins over it.
HYPR_ENV = ("ELECTRON_OZONE_PLATFORM_HINT", "QT_QPA_PLATFORMTHEME", "TERMINAL")


def check_environment_d(folder=None):
    """A file in ~/.config/environment.d that sets a variable Drift sets (one an older shell left sets TERMINAL):
    the session starts with it, and Drift's value (Settings → Default apps for $TERMINAL) never comes."""
    folder = folder or CONFIG_HOME / "environment.d"
    found = []
    for f in sorted(folder.glob("*.conf")) if folder.is_dir() else []:
        try:
            lines = f.read_text(errors="replace").splitlines()
        except OSError:
            continue
        names = [n for n in HYPR_ENV if any(re.match(rf"\s*(export\s+)?{n}\s*=", l) for l in lines)]
        if names:
            found.append(f"{rel(f)} ({', '.join(names)})")
    if found:
        # no-fix: the user's own environment file
        report("WARN", f"{'; '.join(found)} sets what Drift sets for apps: the session starts with that value and Drift's never comes (Settings → Default apps for $TERMINAL). Remove those lines and log in again")
    else:
        report("ok", "No file in ~/.config/environment.d sets a variable Drift sets")


def check_lock(reg):
    """The lock screen: hyprlock is there, hypridle starts it with the linked config, and the font and
    rounding that config sources are Appearance's."""
    if not any(p["id"] == "idle" for p in active_parts(reg)):
        return
    before = common.fails, common.warns
    fix = deps.hint(["hyprlock"])
    if fix:
        report("WARN", f"hyprlock not installed ({fix}): no lock screen", fix=repair("drift", "deps", "--install"))
    conf = DRIFT_CONFIG / "hyprlock.conf"
    idle = DRIFT_CONFIG / "hypridle.conf"
    cmd = re.search(r"^\s*lock_cmd\s*=.*\bhyprlock\s+(?:-c|--config)\s+\"?([^\"\n]+)", idle.read_text() if idle.is_file() else "", re.M)
    used = Path(cmd[1].strip().replace("$HOME", str(HOME))) if cmd else None
    if used != conf:
        report("FAIL", f"{rel(idle)} does not start hyprlock with {rel(conf)}: locking shows another screen or none (`drift apply --reload`)", fix=repair("drift", "apply", "--reload"))
    elif conf.resolve() != (REPO / "config/hyprlock.conf").resolve() or not conf.is_file():
        report("FAIL", f"{rel(conf)} is not the repo's config/hyprlock.conf (`drift install --parts idle`)", fix=repair("drift", "install", "--parts", "idle"))
    style = load("drift_apply_style", PARTS / "style/apply.py")
    defaults, _ = read_defaults(PARTS / "style/defaults.js")
    store = read_store()
    if store is not None:
        want = generated(style, values("driftStyle", style.LIMITS, store.get("driftStyle", {}), defaults), None)[DRIFT_CONFIG / style.FILE]
        target = DRIFT_CONFIG / style.FILE
        if not target.is_file() or target.read_text() != want:
            report("WARN", f"{rel(target)} is missing or old: the lock screen's font and rounding differ from Settings → Appearance (`drift apply`)", fix=repair("drift", "apply"))
    if (common.fails, common.warns) == before:
        report("ok", f"lock screen: hyprlock with {rel(conf)}, font and rounding from Appearance")


def check_cursor_theme(store=None, dirs=None):
    """The chosen cursor theme must be installed, or Hyprland and the apps fall back to another one."""
    store = read_store() if store is None else store
    if store is None:
        return
    inp = load("drift_apply_input", PARTS / "input/apply.py")
    defaults, _ = read_defaults(PARTS / "input/defaults.js")
    theme = values("driftInput", inp.LIMITS, store.get("driftInput", {}), defaults)["cursorTheme"]
    if not inp.theme_missing(theme, dirs or inp.ICON_DIRS):
        return
    pkg = "`bibata-cursor-theme` (Arch: AUR)" if theme.startswith("Bibata") else "its cursor theme package"
    # no-fix: a package to install or a theme to pick in Settings, the user's choice
    report("WARN", f"cursor theme {theme} not found in ~/.icons, ~/.local/share/icons or /usr/share/icons: apps and Hyprland draw a fallback cursor (install {pkg}, or pick another in Settings → Keyboard & Mouse)")


# Other polkit agents a desktop starts. polkitd takes one per session: whichever registers first
# asks for every password, the other never shows.
OTHER_AGENTS = {
    "hyprpolkitagent": "`systemctl --user disable --now hyprpolkitagent`",
    "polkit-gnome-authentication-agent-1": "take it out of your autostart",
    "polkit-kde-authentication-agent-1": "take it out of your autostart",
    "polkit-mate-authentication-agent-1": "take it out of your autostart",
    "lxpolkit": "take it out of your autostart",
    "lxqt-policykit-agent": "take it out of your autostart",
    "xfce-polkit": "take it out of your autostart",
    "soteria": "take it out of your autostart",
}


def other_agents(cmds):
    """The polkit agents other than Drift's among these argvs, by program name."""
    return running(cmds, OTHER_AGENTS)


def check_polkit(reg, cmds=None, registered=None):
    """The password dialog is the session's one polkit agent: no other agent runs, and polkitd took
    drift-polkit's registration (`registered`: what its IPC answers, asked when None)."""
    if not any(p["id"] == "polkit" for p in active_parts(reg)):
        return
    others = other_agents(own_commands() if cmds is None else cmds)
    for a in others:
        # no-fix: another program the user runs; which one to keep is theirs
        report("FAIL", f"polkit agent {a} runs next to Drift's password dialog: only one of them is asked, the other never shows ({OTHER_AGENTS[a]}, then `systemctl --user restart drift-polkit`)")
    if registered is None:
        if run(["systemctl", "--user", "is-active", "drift-polkit"])[1].strip() != "active":
            return  # check_services reports it
        registered = run(["qs", "-c", "polkit", "ipc", "call", "polkit", "registered"], 10)[1].strip() == "true"
    if not registered:
        # no-fix: another agent registered first; which one to stop is the user's call
        report("FAIL", "drift-polkit is not the session's polkit agent (another one registered first): no Drift password dialog; stop the other agent, then `systemctl --user restart drift-polkit`")
    elif not others:
        report("ok", "password dialog: drift-polkit is the session's only polkit agent")


def check_bt_agent(reg, cmds=None, bar_up=None, adapter=None):
    """Bluetooth pairing asks in Drift's prompt: the bar runs drift-bt-agent and no other pairing
    agent (blueman-applet) takes the requests. `bar_up`, `adapter`: asked when None."""
    if not any(p["id"] == "bluetooth" for p in active_parts(reg)):
        return
    if adapter is None:
        adapter = any(Path("/sys/class/bluetooth").glob("hci*"))
    if not adapter:
        return
    cmds = own_commands() if cmds is None else cmds
    others = running(cmds, PAIRING_AGENTS)
    if others:
        # no-fix: another program in the user's autostart
        report("WARN", f"Bluetooth pairing: {', '.join(others)} answers pairing requests, so Drift's prompt stays out of its way (take it out of your autostart to pair in Drift)")
        return
    if bar_up is None:
        bar_up = run(["systemctl", "--user", "is-active", "drift-bar"])[1].strip() == "active"
    if not bar_up:
        return  # check_services reports it
    if not any(process_name(c) == "drift-bt-agent" for c in cmds):
        # no-fix: one of several causes, the text names each
        report("FAIL", "Bluetooth pairing: drift-bt-agent does not run in the Drift bar, so a keyboard or phone that needs a code can't pair (`drift deps`, `drift install`, then `drift reload bar`)")
    else:
        report("ok", "Bluetooth pairing: drift-bt-agent runs in the Drift bar, no other pairing agent")


def check_shortcuts(reg):
    need = [s for p in active_parts(reg) for s in p.get("shortcuts", [])]
    if not need:
        return
    code, out = run(["hyprctl", "globalshortcuts"])
    if code != 0:
        # no-fix: not in a Hyprland session
        report("WARN", "hyprctl not reachable (not in a Hyprland session?)")
        return
    missing = [n for n in need if n not in out]
    if missing:
        # no-fix: a surface that is not running; the services check names it
        report("FAIL", "global shortcuts missing (Super tap / Super+Tab / dock sync broken): " + ", ".join(missing))
    else:
        report("ok", f"{len(need)} global shortcuts registered")


def check_untracked():
    """New files nobody added: they work here, and are missing everywhere else."""
    if not (REPO / ".git").exists():
        return
    code, out = run(["git", "-C", str(REPO), "status", "--porcelain", "--untracked-files=all"])
    files = [l[3:] for l in out.splitlines() if l.startswith("??")]
    # Tracked edits: `drift update` refuses them, so say it now, not at update time.
    edited = [l[3:] for l in out.splitlines() if not l.startswith("??")]
    if edited:
        # no-fix: the edits are the user's (commit, or `drift update --stash`)
        report("WARN", f"{len(edited)} tracked file(s) edited here: " + ", ".join(edited)
               + " — commit them, or `drift update --stash` keeps them across an update")
    if files:
        # no-fix: only the user knows whether a file belongs in git
        report("WARN", f"{len(files)} file(s) not in git: " + ", ".join(files[:6]) + (" …" if len(files) > 6 else "") + " — `drift git add`")
    elif not edited:
        report("ok", "every file in the repo is tracked (or ignored on purpose), no local edits")


def check_code():
    """The git hooks (the only gate, no CI runs) and whether this code passed `drift test` here. Doctor
    runs no suite itself: `drift update` ends with it, and a test that fails under load is no
    install problem."""
    if not (REPO / ".git").exists():
        return
    code, out = run(["git", "-C", str(REPO), "config", "core.hooksPath"])
    path = out.strip()
    if code != 0 or not path:
        report("WARN", "git hooks off: commits and pushes here run no tests (`drift install` turns them on)", fix=repair("drift", "install"))
    elif (REPO / path).resolve() != (REPO / "hooks").resolve():
        report("WARN", f"git hooks point at {path}, not the repo's hooks/: commits and pushes here skip Drift's tests (`drift install`)", fix=repair("drift", "install"))
    else:
        report("ok", "git hooks on: commits run `drift test --staged`, pushes the full run on the commit")
    words = deny.load()
    if words:
        for p in deny.identity_problems(words):
            # no-fix: only the user knows who they want to be here
            report("WARN", f"commits in this checkout would carry a word that must not leave this machine: {p} (`drift git config user.email …`)")
    check_tested(work_tree(), git_out("rev-parse", "-q", "--verify", "HEAD^{tree}"))
    check_daily()


def check_tested(tree, head_tree, daily=None, timer=None):
    """Whether this code passed `drift test` here. A WARN only for code nobody committed: a
    commit that reached this checkout passed the pre-push hook on the machine that pushed it, and
    `main`'s merge is tested by the daily run (where it is on), so after `drift update` this is a
    note, not a problem. A daily run that failed on this very code is a WARN of `check_daily`."""
    daily = daily_state() if daily is None else daily
    if passed_before(tree):
        report("ok", f"this code ({tree[:10]}) passed `drift test` on this machine")
    elif tree is None or tree != head_tree:
        # no-fix: `drift test` is the check, a long run the user starts
        report("WARN", f"this code ({(tree or 'no tree')[:10]}) has changes nobody committed and has not passed `drift test` here")
    elif daily.get("tree") == tree and not daily.get("passed"):
        report("ok", f"this code ({tree[:10]}) failed the daily run (below)")
    else:
        on = daily_on() if timer is None else timer
        report("ok", f"this code ({tree[:10]}) has not run `drift test` on this machine yet (a note: "
                     + ("the daily run tests main next)" if on else "`drift test`, or `drift test --daily on` on the machine that develops Drift)"))


SHOWCASE_LEFT = 5


def check_showcase_left(tmp=Path("/tmp"), uid=None):
    """The showcase's work folders (`/tmp/ds.*`) of this user: a run that was killed or ran with
    `--keep` leaves one, and /tmp is RAM on a tmpfs. The next showcase run removes those a
    day old; more than a few is a WARN with their size."""
    uid = os.getuid() if uid is None else uid
    found = []
    for d in tmp.glob("ds.??????"):
        try:
            if d.is_dir() and not d.is_symlink() and d.stat().st_uid == uid:
                found.append(d)
        except OSError:
            pass
    if len(found) <= SHOWCASE_LEFT:
        return
    size = 0
    for d in found:
        for f in d.rglob("*"):
            try:
                if f.is_file() and not f.is_symlink():
                    size += f.stat().st_size
            except OSError:
                pass
    # no-fix: tests/showcase/make.sh removes them; one may still be in use
    report("WARN", f"{len(found)} showcase folders in {tmp} ({size // 2**20} MB of RAM on a tmpfs): the next "
                   f"`tests/showcase/make.sh` removes those a day old, `rm -rf {tmp}/ds.*` all (none may be running)")


def check_daily(daily=None):
    """The last daily run of `origin/main` (`drift test --daily on`), when one is recorded: a WARN
    when it failed, so Settings → Updates shows it too."""
    line = daily_line(daily_state() if daily is None else daily)
    if line:
        report(*line)


SYSUPDATES_STALE = 2 * 86400   # the timer counts every 4 h; a source silent for 2 days is a problem


def check_sysupdates(path=None, now=None):
    """The system's pending updates as drift-sysupdates last counted them (Settings → Updates →
    System): a note with the counts, a WARN for a source that has not answered for 2 days (no
    network for that long, a broken mirror) and when the count itself is that old (the timer is off)."""
    path = path or DRIFT_STATE / "updates/system.json"
    now = time.time() if now is None else now
    state = load_json(path)[0] if path.exists() else None
    if not state:
        report("ok", "system updates: not counted yet (drift-sysupdates.timer counts them)")
        return
    names = {"packages": "packages", "flatpak": "Flatpak", "firmware": "firmware"}
    found = [f"{s['count']} {names[k]}" for k, s in ((k, state.get(k)) for k in names) if s and "count" in s]
    restart = " · restart needed" if (state.get("restart") or {}).get("needed") else ""
    report("ok", "system updates: " + (", ".join(found) or "no source here") + restart)
    if now - state.get("checked", 0) > SYSUPDATES_STALE:
        report("WARN", "system updates: last counted " + time.strftime("%Y-%m-%d %H:%M", time.localtime(state.get("checked", 0)))
               + " (`systemctl --user enable --now drift-sysupdates.timer`)", fix=repair("systemctl", "--user", "enable", "--now", "drift-sysupdates.timer"))
    for k, name in names.items():
        s = state.get(k) or {}
        if s.get("error") and now - s.get("ok", 0) > SYSUPDATES_STALE:
            since = time.strftime("%Y-%m-%d %H:%M", time.localtime(s["ok"])) if s.get("ok") else "never"
            # no-fix: the source's own error (network, mirror)
            report("WARN", f"system updates: {name} not counted since {since}: {s['error']}")


def save_result(path=None):
    """The last doctor's verdict, for Settings → Updates: ~/.local/state/drift/doctor.json."""
    path = path or DRIFT_STATE / "doctor.json"
    result = {"time": int(time.time()), "fails": common.fails, "warns": common.warns,
              "problems": [i for i in common.items if i["level"] != "ok"]}
    try:
        write_atomic(path, json.dumps(result, indent=1))
    except OSError:
        pass
    return result


def doctor(repair=False):
    try:
        checks()
    finally:
        result = save_result()
    if repair:
        return run_fixes(result["problems"])
    if common.json_out:
        print(json.dumps(result))


def fix_text(f):
    """The command as the user types it: `drift …` asks for the password itself where it needs it."""
    sudo = f["root"] and f["argv"][0] != "drift"
    return ("sudo " if sudo else "") + shlex.join(f["argv"])


def run_fixes(problems):
    """`drift doctor --fix`: every problem's own fix, each command once, in the order found;
    a fix that needs root is only named. Then the check again: 0 when it is clean."""
    fixes = list({fix_text(p["fix"]): p["fix"] for p in problems if p.get("fix")}.values())
    if not fixes:
        print("\nNothing doctor can fix by itself" + (" (the problems above say what to do)." if problems else "."))
        return 1 if problems else 0
    print()
    by_hand = []
    for f in fixes:
        if f["root"]:
            by_hand.append(fix_text(f))
            continue
        argv = [str(REPO / "bin/drift")] + f["argv"][1:] if f["argv"][0] == "drift" else f["argv"]
        print(f"$ {fix_text(f)}", flush=True)
        code, out = run(argv, timeout=600)
        print("\n".join("  " + l for l in out.strip().splitlines()[-4:]))
        if code:
            print(f"  (ended with {code})")
    for c in by_hand:
        print(f"as root, by hand: {c}")
    print("\nChecking again:", flush=True)
    common.fails = common.warns = 0
    common.items.clear()
    try:
        checks()
    finally:
        result = save_result()
    return 1 if result["fails"] else 0


def checks():
    reg = lint()
    check_drop_ins()
    check_install(reg)
    check_session_units()
    check_settings(reg)
    check_pending_update()
    check_off(reg)
    if LIVE:
        check_inotify()
    check_fallback_units(reg)
    check_hypr_module(reg)
    if "greeter" not in off_ids():
        greeter.check()
    if not LIVE:
        return
    check_services(reg)
    check_failed_units()
    check_memory()
    check_tools(reg)
    check_needs(reg)
    check_calendar(reg)
    check_portals()
    check_keyring()
    check_ssh_agent()
    check_unit_dropins()
    check_heal(reg)
    check_unit_programs()
    check_icon()
    check_session()
    check_greetd()
    check_wallpaper()
    check_display_rules()
    check_hyprland()
    check_option_overrides()
    check_own_hypr()
    check_environment_d()
    check_lock(reg)
    check_cursor_theme()
    check_polkit(reg)
    check_bt_agent(reg)
    check_shortcuts(reg)
    check_untracked()
    check_code()
    check_showcase_left()
    check_sysupdates()
