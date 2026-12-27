"""Screen & Sleep for `drift apply` (bin/drift_lib/apply.py), from the driftIdle settings:

- hypridle.conf: what drift-idle.service (hypridle) runs after how many idle minutes.
- lid-settings.lua: what closing the lid does, for hypr/drift/lid.lua.
- lid-inhibit: there while either lid setting (with and without external monitors) is not
  "suspend". drift-lid.service runs only then, and only in a Drift session, and holds logind's handle-lid-switch inhibitor (as GNOME's gsd-power does), so logind leaves the lid to
  lid.lua. Without it, logind suspends on lid close whenever it counts the laptop as undocked, and
  external screens that drop off when they go dark (a dock's MST monitors) make it undocked.
- lock-text.conf: what the lock screen (config/hyprlock.conf) writes that follows other pages: the
  time in Region & Location's time format, the date in its language of dates, the keyboard layout
  in the password field when Keyboard & Mouse has more than one."""
import os
import re

FILES = ("hypridle.conf", "lid-settings.lua", "lid-inhibit", "lock-text.conf")
# The lock screen's time and date follow Region & Location, its layout hint Keyboard & Mouse.
READS = ("driftRegion.timeFormat", "driftRegion.dateLanguage", "driftInput.kbLayout")

# Minutes: 0 = never, at most a day. Lid closed: nothing, internal screen off, lock (and the
# internal screen off), suspend (logind's own handling, no inhibitor), hibernate.
LIMITS = {
    "screenOffMinutes": (0, 1440),
    "lockMinutes": (0, 1440),
    "suspendMinutes": (0, 1440),
    "batteryScreenOffMinutes": (0, 1440),
    "batteryLockMinutes": (0, 1440),
    "batterySuspendMinutes": (0, 1440),
    "lidClosed": re.compile(r"^(nothing|screenOff|lock|suspend|hibernate)$"),
    # Without external monitors: suspend, hibernate, lock (and the screen dark), nothing.
    "lidUndocked": re.compile(r"^(nothing|lock|suspend|hibernate)$"),
}

DPMS_OFF = "hyprctl dispatch 'hl.dsp.dpms({ action = \"disable\" })'"
# Back on: every screen but the internal one of a closed lid (drift.screens_on, hypr/drift/lid.lua),
# or all of them where the module did not load.
DPMS_ON = "hyprctl eval 'if drift and drift.screens_on then drift.screens_on() else hl.dispatch(hl.dsp.dpms({ action = \"enable\" })) end'"
LOCK = "loginctl lock-session"
# Before sleep: lock, then wait (at most 3 s, logind's delay is 5 s) until hyprlock runs, so the
# lock screen is up before the machine goes to sleep and is there when it wakes.
LOCK_AND_WAIT = f"{LOCK}; i=0; while [ $i -lt 30 ] && ! pidof hyprlock >/dev/null; do sleep 0.1; i=$((i+1)); done"


# On battery: a battery says Discharging. hypridle has no condition of its own, so with "Other
# times on battery" each timeout's command asks first, when it fires: the mains times act only on mains,
# the battery times only on battery. The kernel's power_supply files are what UPower reads too (no
# process, no D-Bus); a machine without a battery is always on mains. `SUPPLY` is for the tests.
SUPPLY = "/sys/class/power_supply"
ON_BATTERY = f"grep -qsx Discharging {SUPPLY}/*/status"
ON_MAINS = f"! {ON_BATTERY}"
# The dim step before the screens go off: the backlight to 30%, back on any input. A mark in the runtime
# dir says this dim saved the brightness, so input after a timeout whose test said no (or a second dim)
# never restores an old saved value.
DIMMED = "$XDG_RUNTIME_DIR/drift-dimmed"
DIM = f"[ -e {DIMMED} ] || {{ brightnessctl -q -s set 30% && touch {DIMMED}; }}"
UNDIM = f"[ -e {DIMMED} ] && rm -f {DIMMED} && brightnessctl -q -r"


def listeners(c, prefix="", when=""):
    """[(seconds, what, lines)] of one set of times (`prefix` "" or "battery"); `when` the shell test
    in front of each command ("" none)."""
    def key(name):
        return prefix + name[0].upper() + name[1:] if prefix else name

    def gated(cmd):
        return f"{when} && {{ {cmd}; }}" if when else cmd
    label = " on battery" if prefix else (" on mains" if when else "")
    out = []
    screen = c[key("screenOffMinutes")]
    if screen:
        out.append((screen * 60, f"screens off{label}", [f"on-timeout = {gated(DPMS_OFF)}", f"on-resume = {DPMS_ON}"]))
        dim = c["dimSeconds"]
        if 0 < dim < screen * 60:
            out.append((screen * 60 - dim, f"dim{label}", [f"on-timeout = {gated(DIM)}", f"on-resume = {UNDIM}"]))
    if c[key("lockMinutes")]:
        out.append((c[key("lockMinutes")] * 60, f"lock{label}", [f"on-timeout = {gated(LOCK)}"]))
    if c[key("suspendMinutes")]:
        out.append((c[key("suspendMinutes")] * 60, f"suspend{label}", [f"on-timeout = {gated('systemctl suspend')}"]))
    return out


def when(seconds):
    """"15 min", "45 s", "14 min 30 s"."""
    m, s = divmod(seconds, 60)
    return " ".join(p for p in (f"{m} min" if m else "", f"{s} s" if s else "") if p)


def hypridle(c):
    out = [
        "#",
        "# Nothing fires while something holds idle off:",
        "# - a Wayland idle inhibitor (video in a browser or mpv, games on Wayland)",
        "# - org.freedesktop.ScreenSaver.Inhibit, which hypridle owns here (Steam, SDL and Proton games,",
        "#   browsers under XWayland)",
        "# - `systemd-inhibit --what=idle` (Quick Settings' \"Keep awake\" in the Drift bar)",
        "# Suspend also waits for logind's sleep locks: `systemctl suspend` refuses while one is held.",
        "",
        "general {",
        "    # `loginctl lock-session`: drift-lock (Super+Alt+L, the power menu, the launcher, the lid) and the",
        "    # timeouts below. drift-lock --hold starts hyprlock again when it crashes.",
        '    lock_cmd = pidof hyprlock || "$HOME/.local/bin/drift-lock" --hold hyprlock -c "$HOME/.config/drift/hyprlock.conf"',
    ]
    if c["lockBeforeSuspend"]:
        out.append("    # Every way into sleep (idle timeout, power menu, lid, systemctl suspend or hibernate) passes logind's PrepareForSleep,")
        out.append("    # which hypridle answers before the machine sleeps.")
        out.append(f"    before_sleep_cmd = {LOCK_AND_WAIT}")
    out += [
        f"    after_sleep_cmd = {DPMS_ON}",
        "    ignore_dbus_inhibit = false",
        "    ignore_systemd_inhibit = false",
        "    ignore_wayland_inhibit = false",
        "}",
    ]
    if c["batteryTimes"]:
        out += ["", "# Other times on battery: each command asks first whether the machine runs on battery (a",
                "# battery Discharging), when it fires; unplugged later, the battery times count from then on."]
        found = listeners(c, "", ON_MAINS) + listeners(c, "battery", ON_BATTERY)
    else:
        found = listeners(c)
    for seconds, what, lines in sorted(found, key=lambda l: l[0]):
        out += ["", f"# {what} after {when(seconds)}", "listener {", f"    timeout = {seconds}"]
        out += [f"    {l}" for l in lines] + ["}"]
    if not found:
        out += ["", "# no timeouts: screens stay on, nothing locks or suspends on its own"]
    return "\n".join(out) + "\n"


# The time formats of Region & Location (kit/bar/clock.js CHOICES) as `date` writes them, as
# Clock.time does: "14:05", "2:05 PM". 24 h with the leading zero (the default, and anything else, as
# in Clock.format) is hyprlock's own $TIME (no process). AM/PM in English words whatever the system
# says (a German LC_TIME has none), as Clock.time's fallback.
TIME = {"H:mm": "%-H:%M", "h:mm AP": "%-I:%M %p", "h:mm": "%-I:%M"}
# Languages whose long date has a dot after the day ("Freitag, 11. Dezember"; Qt's long date formats,
# kit/bar/dates.js reads the same), and locales that put the month first ("Friday, December 11").
DAY_DOT = {"de", "da", "nb", "nn", "no", "fi", "cs", "sk", "sl", "hr", "bs", "sr", "et", "is", "fo"}
MONTH_FIRST = {"en_US", "en_CA", "en_PH", "en_AS", "en_GU", "en_UM", "en_VI", "en_MH", "en_PR"}
NUMBERS = '<span font_features="tnum">{}</span>'


def lock_time(fmt):
    """The lock screen's time label: hyprlock's $TIME, or `date` once a second."""
    pattern = TIME.get(fmt)
    if pattern is None:
        return NUMBERS.format("$TIME")
    return "cmd[update:1000] LC_TIME=C date +'" + NUMBERS.format(pattern) + "'"


def lock_date(language, env):
    """The date line under the time, Dates.text(…, "long") of kit/bar/dates.js in `date`'s words:
    English (Region & Location → Language of dates) or the system's (LC_ALL, LC_TIME, LANG)."""
    system = env.get("LC_ALL") or env.get("LC_TIME") or env.get("LANG") or "C"
    name = re.split(r"[.@]", system)[0]
    english = language == "english" or name in ("C", "POSIX", "")
    lang = "en" if english else name.split("_")[0]
    if lang in DAY_DOT:
        pattern = "%A, %-d. %B"
    elif not english and name in MONTH_FIRST:
        pattern = "%A, %B %-d"
    else:
        pattern = "%A, %-d %B"
    return "cmd[update:60000] " + ("LC_TIME=C " if english else "") + "date +'" + pattern + "'"


def lock_text(c, env):
    from drift_lib.helpers import as_list
    layouts = as_list(c.get("driftInput.kbLayout"))
    return "\n".join([
        "# From Region & Location (time format, language of dates) and Keyboard & Mouse (layouts); config/hyprlock.conf sources it.",
        f"$drift_lock_time = {lock_time(c.get('driftRegion.timeFormat'))}",
        f"$drift_lock_date = {lock_date(c.get('driftRegion.dateLanguage'), env)}",
        "$drift_lock_placeholder = Password" + ("  ·  $LAYOUT" if len(layouts) > 1 else ""),
    ]) + "\n"


def logind_lid(c):
    """True when logind keeps the lid: both settings are "suspend", so lid.lua
    binds nothing.
    Otherwise drift-lid holds logind's lid switch and lid.lua acts, suspending itself when nothing
    else is on and the setting without external monitors says so."""
    return c["lidClosed"] == "suspend" and c["lidUndocked"] == "suspend"


def generate(c, lua):
    """{file in ~/.config/drift: text, or None to remove it} for the checked values `c`; the lock
    screen's date takes this process's language."""
    lid = {"lidClosed": c["lidClosed"], "lidUndocked": c["lidUndocked"]}
    return {
        "hypridle.conf": hypridle(c),
        "lid-settings.lua": f"\nreturn {lua(lid)}\n",
        "lid-inhibit": None if logind_lid(c) else f"# drift-lid.service holds logind's handle-lid-switch inhibitor while this file exists.\n{c['lidClosed']} {c['lidUndocked']}\n",
        "lock-text.conf": lock_text(c, os.environ),
    }


def units(c):
    """On every `drift apply`, not only with --reload: the inhibitor follows the lid setting at once,
    so a changed setting never waits for the next login to protect the lid."""
    return [("stop" if logind_lid(c) else "start", "drift-lid.service")]


def live(c, changed, run):
    """hypridle reads its config once: restart it if it runs. Hyprland reloads lid-settings.lua on
    its own (lid.lua requires it by its absolute path)."""
    return [run(["systemctl", "--user", "try-restart", "drift-idle.service"])] if changed else []
