"""`drift new`: scaffold a widget or surface, or a drop-in widget on this machine."""
import json
import os
import re
import shutil
from string import Template

from .common import rel, report
from .docs import write_docs
from .install import install, installs_here, linked_checkout
from .paths import EXAMPLES, LIVE, PARTS, REPO, SURFACES, SYSTEMD, TEMPLATES, TESTS, USER_WIDGETS
from .registry import all_parts, folder_qmldir, registry, repo_paths


# Ids the bar resolves before a drop-in (surfaces/bar/bar/BarStrip.qml `widget()`): its own
# widgets and the layout's marks; kit/qs/UserWidgets.qml `barIds` holds the same list.
BAR_IDS = {"workspaces", "tray", "separator", "spacer"}


def new_drop_in(folder, name, example=None):
    """templates/drop-in, or `example` of examples/widgets, copied to ~/.config/drift/widgets/<folder>,
    named; off the bar until put on it in Settings → Bar. Machine-local, nothing in the repo."""
    src = EXAMPLES / example if example else TEMPLATES / "drop-in"
    if example and example not in (names := sorted(d.name for d in EXAMPLES.iterdir() if d.is_dir())):
        report("FAIL", f"no example {example!r}: " + ", ".join(names))
        return
    if not re.fullmatch(r"[a-z][A-Za-z0-9]*", folder):
        report("FAIL", f"drop-in name {folder!r}: a lowercase letter first, then letters and digits (agenda, weatherRadar)")
        return
    if folder in BAR_IDS or folder in {p["id"] for p in all_parts(registry())}:
        report("FAIL", f"drop-in name {folder!r} is one of Drift's own widgets: the bar would draw that one and never the drop-in; pick another name")
        return
    dst = USER_WIDGETS / folder
    if dst.exists():
        report("FAIL", f"{rel(dst)} exists already")
        return
    shutil.copytree(src, dst)
    manifest = dst / "widget.json"
    data = json.loads(manifest.read_text())
    data["name"] = name.strip() or (data["name"] if example else human(folder[0].upper() + folder[1:]))
    manifest.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    readme = dst / "README.md"
    readme.write_text(re.sub(r"\A# .*", lambda m: f"# {data['name']}", readme.read_text()))
    report("ok", f"created {rel(dst)}: " + ", ".join(sorted(f.name for f in dst.iterdir())) + " (docs/WIDGETS.md); put it on the bar in Settings → Bar → Layout")


def human(name):
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", " ", name)


def free_key(name, reg):
    """A key nothing of Drift's binds (parts/keys/drift-keys.json and every part.json `keys`):
    Super+Alt with a letter of the name, else Super+Alt+Shift with one; None when all are taken."""
    from .keys import drift_list, key_id, parse_spec
    taken = {key_id(*parse_spec(k["key"])) for k in drift_list()}
    taken |= {key_id(*parse_spec(k["key"])) for p in all_parts(reg) for k in p.get("keys", [])}
    for mods in ("SUPER + ALT", "SUPER + ALT + SHIFT"):
        for c in dict.fromkeys(name.upper()):
            spec = f"{mods} + {c}"
            if c.isalpha() and key_id(*parse_spec(spec)) not in taken:
                return spec
    return None


def last_page(reg, group):
    """The last page of a settings group by the parts' `pageAfter` (surfaces/settings/nav.js): the one
    of the group no other page of it names, the one the next group's first page names before others;
    None with no page there."""
    pages = [p for p in all_parts(reg) if p.get("store") and p.get("group") == group]
    named = {p.get("pageAfter") for p in pages}
    elsewhere = {p.get("pageAfter") for p in all_parts(reg) if p.get("store") and p.get("group") != group}
    ends = sorted((p["store"] not in elsewhere, p["store"]) for p in pages if p["store"] not in named)
    return ends[0][1] if ends else None


def render(src, dst, values):
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(Template(src.read_text()).substitute(values))


def new_part(kind, name, what):
    reg = registry()
    if kind == "widget":
        if not re.fullmatch(r"[A-Z][A-Za-z0-9]+", name):
            report("FAIL", f"widget name {name!r}: CamelCase with a capital first (DiskSpace, WindowTitle)")
            return
        Name, part_id = name, name[0].lower() + name[1:]
    elif kind == "surface":
        if not re.fullmatch(r"[a-z][a-z0-9]+", name):
            report("FAIL", f"surface name {name!r}: lowercase letters and digits (overview, clipboard)")
            return
        Name, part_id = name.capitalize(), name
    else:
        report("FAIL", f"unknown kind {kind!r}: widget | surface")
        return
    pid = "drift" + Name
    what = what.strip().rstrip(".") or f"drift · {human(Name)}"
    v = {"pid": pid, "Pid": pid[0].upper() + pid[1:], "Name": Name, "name": name, "id": part_id, "human": human(Name),
         "what": what, "appid": "drift" + name.lower(), "service": "drift-" + name.lower()}
    d = PARTS / part_id
    clash = [rel(x) for x in (d, SURFACES / name, SYSTEMD / f"{v['service']}.service") if x.exists() and (kind == "surface" or x == d)]
    clash += [f"part {p['id']}" for p in all_parts(reg) if p["id"] == part_id or p.get("store") == pid]
    if clash:
        report("FAIL", f"{name} exists already: " + ", ".join(clash))
        return

    t = TEMPLATES / kind
    render(t / "defaults.js", d / "defaults.js", v)
    render(t / "Settings.qml", d / "Settings.qml", v)
    entry = {"kind": kind, "name": v["human"], "what": what, "icon": "widgets" if kind == "widget" else "web_asset", "store": pid}
    # Every part has its README, in the outline lint holds it to.
    render(t / "README.md", d / "README.md", v)
    if kind == "widget":
        render(t / "Widget.qml", d / "Widget.qml", v)
    else:
        q = SURFACES / name
        render(t / "qs/shell.qml", q / "shell.qml", v)
        render(t / "qs/Config.qml", q / "Config.qml", v)
        render(t / "qs/Surface.qml", q / f"{Name}.qml", v)
        render(t / "qs/State.qml", q / f"{Name}State.qml", v)
        render(t / "qs/Card.qml", q / "Card.qml", v)
        render(t / "qs/tests/shell.qml", TESTS / "qml" / name / "shell.qml", v)
        render(t / "service", SYSTEMD / f"{v['service']}.service", v)
        dropin = SYSTEMD / f"{v['service']}.service.d"
        dropin.mkdir()
        shutil.copy(SYSTEMD / "drift-clipboard.service.d/memory-thp.conf", dropin / "memory-thp.conf")
        for k in ("kit", "parts"):
            os.symlink(f"../../{k}", q / k)
        entry.update(qs=name, service=v["service"], shortcuts=[f"{v['appid']}:toggle-"])
        # Its key and its page's place: `drift apply` binds the one, the settings app reads the other.
        key = free_key(name, reg)
        if key:
            entry["keys"] = [{"key": key, "description": v["human"]}]
        # The side list's group (docs/STANDARDS-SETTINGS.md → The side list): Desktop until its author moves it.
        entry["group"] = "Desktop"
        after = last_page(reg, "Desktop")
        if after:
            entry["pageAfter"] = after
    (d / "qmldir").write_text(folder_qmldir(d))
    (d / "part.json").write_text(json.dumps(entry, indent=4, ensure_ascii=False) + "\n")
    entry = dict(entry, id=part_id)
    reg = registry()
    write_docs(reg)
    report("ok", f"created {kind} {part_id}: " + ", ".join(repo_paths(entry)))
    if LIVE and not installs_here():
        # A worktree: nothing under $HOME, no systemctl; the installed checkout gets it with the merge.
        report("ok", f"not installed: {REPO} is not the checkout linked into your home ({linked_checkout() or 'none'}); "
                     "`drift update` installs it there after the merge")
        return
    install([entry])
    if not LIVE:
        return
    steps = []
    if kind == "widget":
        steps += [f"put it on the bar in Settings → Bar → Layout",
                  "after a change to Widget.qml: drift reload bar"]
    else:
        steps += [f"systemctl --user enable --now {v['service']}",
                  (f"hyprctl reload: {entry['keys'][0]['key']} opens it (part.json `keys`; its drift-* layer needs no rule)" if entry.get("keys")
                   else "give it a key in part.json `keys`, then hyprctl reload")]
    steps += ["build it (docs/STANDARDS.md), `drift lint` as you go", "drift test && drift git add -A && drift git commit"]
    print("\nnext:\n" + "\n".join(f"  {i + 1}. {s}" for i, s in enumerate(steps)))
