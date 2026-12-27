"""`drift doctor` for what Drift relies on beside its parts: the colours, Bluetooth, and Drift's own
units for a distro package without one (cliphist, the clipboard part's)."""
from pathlib import Path

from .common import fix as repair, report, run
from .paths import CONFIG_HOME, UNITS
from .registry import active_parts, installed_parts, system_unit

# Bluetooth adapters the kernel knows (hci0 …); a test points it at an empty folder.
BLUETOOTH_ADAPTERS = Path("/sys/class/bluetooth")


def check_fallback_units(reg):
    """A unit Drift ships for a package without one (cliphist on Ubuntu) must not shadow the distro's own."""
    for p in active_parts(reg):
        for u in p.get("fallbackUnits", []):
            link = UNITS / f"{u}.service"
            if link.is_symlink() and system_unit(u):
                report("WARN", f"{u}.service: Drift's fallback link shadows the system's own unit (`rm {link}`)", fix=repair("rm", str(link)))


def check_tools(reg):
    """Live only: colours, Bluetooth. The programs the parts need are check_needs', the units
    check_services'."""
    if not installed_parts(reg):
        return
    if not all((CONFIG_HOME / f).is_file() for f in ("drift/colors.json", "hypr/hyprtoolkit.conf")):
        report("WARN", "colours: not written here, the surfaces and Hyprland's own dialogs use default colours (`drift theme`)", fix=repair("drift", "theme"))

    # Without an adapter there is nothing to pair (check_bt_agent looks there too).
    if not any(BLUETOOTH_ADAPTERS.glob("hci*")):
        return
    state = run(["systemctl", "is-active", "bluetooth"])[1].strip()
    if state == "active":
        report("ok", "Bluetooth: bluetooth.service is up (pairing by drift-bt-agent)")
    else:
        report("WARN", f"Bluetooth: bluetooth.service is {state}", fix=repair("systemctl", "start", "bluetooth", root=True))
