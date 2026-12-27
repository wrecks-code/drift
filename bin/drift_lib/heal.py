"""`drift heal`: restart a Drift surface whose GPU context died; `drift heal --failed <unit>`: say
that a Drift unit stopped for good.

When the NVIDIA driver resets after a GPU fault (Xid 13 from a game), Quickshell keeps running
but every eglSwapBuffers fails, so the surface draws nothing and systemd still sees it active.
Qt 6 / QtWayland only log the failure; there is no device-lost recovery for EGL on Wayland. So
this follows the journal of the drift-* user units and restarts the one that logs it, at most
once per RATE_S per unit so a GPU reset loop can't turn into a restart storm. Runs as
drift-heal.service, only where the NVIDIA driver is loaded; only drift-* units are touched.

`--failed` runs as drift-failed@<unit>.service, which every Drift unit names in OnFailure=: systemd
starts it once the unit gave up (its start limit, 5 starts in 60 s), not on each restart.
It sends a notification with Restart, Journal and Copy report (`drift report --for-agent`: a
report a coding agent can read, on the clipboard) and waits for the answer. With
driftUpdates.crashReport on, it first writes that report to ~/.local/state/drift/last-crash.md. When the notification
service itself is the unit that failed, nothing can show it; `drift doctor` still says FAIL.
"""
import json
import subprocess
import time

from .helpers import notify_args

PATTERN = "eglSwapBuffers failed"
SELF = "drift-heal.service"
RATE_S = 60
RESTART_S = 30
# How long the notice waits for an answer. notify-send --wait also hangs when it never reached a server.
ANSWER_S = 3600


def restart(unit, reset=False):
    """(ok, error text) of a restart that waits at most RESTART_S; `reset` clears a failed state first."""
    try:
        if reset:
            subprocess.run(["systemctl", "--user", "reset-failed", unit], capture_output=True, timeout=10)
        r = subprocess.run(["systemctl", "--user", "restart", unit], capture_output=True, text=True, timeout=RESTART_S)
        return r.returncode == 0, r.stderr.strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        return False, str(e)


def heal(rate_s=RATE_S):
    last = {}
    cmd = ["journalctl", "--user", "-f", "-n", "0", "-o", "json", "-g", PATTERN]
    with subprocess.Popen(cmd, stdout=subprocess.PIPE, text=True) as j:
        print(f"watching drift-* units for lost GPU contexts (one restart per unit per {rate_s} s)", flush=True)
        for line in j.stdout:
            try:
                unit = json.loads(line).get("_SYSTEMD_USER_UNIT", "")
            except ValueError:
                continue
            if not unit.startswith("drift-") or unit == SELF:
                continue
            now = time.monotonic()
            if now - last.get(unit, -rate_s) < rate_s:
                continue
            last[unit] = now
            print(f"{unit} lost its GPU context (swap failed), restarting it", flush=True)
            ok, err = restart(unit)
            if not ok:
                print(f"restart of {unit} failed: {err}", flush=True)
    return 1


def unit_info(unit):
    """{Description, Result, NRestarts, ActiveState} of a user unit ({} when systemctl does not answer)."""
    try:
        r = subprocess.run(["systemctl", "--user", "show", "-p", "Description,Result,NRestarts,ActiveState", unit],
                           capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return {}
    return dict(l.split("=", 1) for l in r.stdout.splitlines() if "=" in l)


def title(unit, description):
    """What the user knows the unit as: "Bar" from "Drift · Bar (Quickshell: …)", else the unit."""
    name = description.split(" (", 1)[0].removeprefix("Drift · ").strip()
    return name or unit.removesuffix(".service")


def notice(unit, info):
    """(summary, body) of the notification."""
    result = info.get("Result", "")
    why = {"start-limit-hit": "it stopped again after each restart",
           "exit-code": "it exited with an error", "signal": "it crashed",
           "core-dump": "it crashed", "timeout": "it did not start in time"}.get(result, f"result: {result or 'unknown'}")
    return (f"{title(unit, info.get('Description', ''))} stopped",
            f"{unit} has failed ({why}) and systemd does not restart it again. Restart tries once more; Journal shows why.")


NOTICE_MS = 30000


def notification_server():
    """True when a notification server owns its name on the session bus (asked, not started)."""
    try:
        r = subprocess.run(["busctl", "--user", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                            "NameHasOwner", "s", "org.freedesktop.Notifications"], capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        return True  # can't tell: notify-send tries, and its failure falls back
    return r.returncode != 0 or r.stdout.strip() != "b false"


def hypr_notice(text):
    """Hyprland's own notice, for when no notification server answers."""
    try:
        r = subprocess.run(["hyprctl", "notify", "3", str(NOTICE_MS), "0", text], capture_output=True, text=True, timeout=5)
        print("shown by Hyprland" if r.returncode == 0 else f"no Hyprland notice: {r.stdout.strip() or r.returncode}", flush=True)
    except (OSError, subprocess.TimeoutExpired) as e:
        print(f"no Hyprland notice: {e}", flush=True)


def keeps_last(conf_file=None):
    """True when crash-report.conf (parts/updates/apply.py, Settings → Updates, "Keep the last crash report") says
    keep-last true; no file, no report."""
    from .paths import DRIFT_CONFIG
    try:
        return "keep-last true" in (conf_file or DRIFT_CONFIG / "crash-report.conf").read_text()
    except OSError:
        return False


def keep_report(unit):
    """last-crash.md, only with driftUpdates.crashReport on (off by default). Never fails the notice."""
    try:
        if not keeps_last():
            return
        from .report import agent_text, write_last_crash
        print(f"wrote {write_last_crash(agent_text(unit))}", flush=True)
    except Exception as e:  # the notice must still come
        print(f"no last-crash.md: {e}", flush=True)


def failed(unit):
    """Tell the user that `unit` failed; act on Restart or Journal. Always 0: a failed notice must
    not fail in turn."""
    info = unit_info(unit)
    if info.get("ActiveState") in ("active", "activating", "reloading"):
        print(f"{unit} runs again: nothing to say", flush=True)
        return 0
    summary, body = notice(unit, info)
    print(f"{summary}: {body}", flush=True)
    keep_report(unit)
    if not notification_server():
        # drift-notifications itself may be the unit that failed: Hyprland's own notice.
        hypr_notice(f"{summary}: {body} (`drift logs {unit}`)")
        return 0
    try:
        r = subprocess.run(notify_args(summary, body, icon="drift", urgency="critical",
                                       actions={"restart": "Restart", "journal": "Journal", "report": "Copy report"}, extra=["--wait"]),
                           capture_output=True, text=True, timeout=ANSWER_S)
    except (OSError, subprocess.TimeoutExpired) as e:
        print(f"no notification: {e}", flush=True)
        return 0
    answer = r.stdout.strip()
    if r.returncode:
        print(f"no notification: {r.stderr.strip() or f'notify-send exited with {r.returncode}'}", flush=True)
        hypr_notice(f"{summary}: {body} (`drift logs {unit}`)")
    elif answer == "restart":
        ok, err = restart(unit, reset=True)
        print(f"restarted {unit}" if ok else f"restart of {unit} failed: {err}", flush=True)
    elif answer == "report":
        from .report import agent_cmd
        agent_cmd(unit)
    elif answer == "journal":
        # Its own transient unit: this one ends right after, and with it everything in its cgroup.
        try:
            subprocess.run(["systemd-run", "--user", "--collect", "--quiet", "--", "xdg-terminal-exec",
                            "journalctl", "--user", "-b", "-e", "-u", unit], capture_output=True, timeout=10)
        except (OSError, subprocess.TimeoutExpired) as e:
            print(f"no journal window: {e}", flush=True)
    return 0
