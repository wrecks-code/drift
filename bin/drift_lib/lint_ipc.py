"""One IPC shape for every surface. `drift lint` fails on:
- a surface's shell.qml without its `SurfaceIpc { target: "<surface>" … }` block, or with an
  `IpcHandler` of its own (only the `test` target for test hooks; `drift` is SurfaceShell's);
- a `SurfaceIpc` or `IpcHandler` anywhere else in surfaces/ and parts/;
- docs/DEVELOPING.md's IPC table out of step with the code: one row per target, its verbs as
  `ipc_rows()` gives them."""
import re

from . import common
from .common import rel, report
from .paths import DEVDOC, KIT, PARTS, REPO, SURFACES

FUNC = re.compile(r"^\s*function (\w+)\(")
BLOCK = re.compile(r"^    (SurfaceIpc|IpcHandler) \{\n(.*?)^    \}\n", re.M | re.S)
TARGET = re.compile(r"^\s*target: \"([\w-]+)\"", re.M)
ROW = re.compile(r"^\| `(\w+)` \| (.*) \|$", re.M)


def kit_verbs():
    """The verbs every SurfaceIpc has, in kit/qs/SurfaceIpc.qml's order."""
    return [m.group(1) for line in (KIT / "qs/SurfaceIpc.qml").read_text().splitlines() if (m := FUNC.match(line))]


def surface_blocks(text):
    """[(kind, target, [own verbs])] of a shell.qml's top-level IPC blocks."""
    found = []
    for kind, body in BLOCK.findall(text):
        target = TARGET.search(body)
        found.append((kind, target.group(1) if target else "", [m.group(1) for line in body.splitlines() if (m := FUNC.match(line))]))
    return found


def ipc_rows():
    """{target: "verb, verb …"}: the kit's verbs that act (all of them with a `surface:`, else `state`
    and the ones the surface declares again), then the surface's own."""
    base = kit_verbs()
    rows = {}
    for shell in sorted(SURFACES.glob("*/shell.qml")):
        text = shell.read_text()
        acts = base if re.search(r"^    surface: \w+", text, re.M) else ["state"]
        for kind, target, own in surface_blocks(text):
            if kind == "SurfaceIpc":
                verbs = [v for v in base if v in acts or v in own] + [v for v in own if v not in base]
                rows[target] = ", ".join(f"`{v}`" for v in verbs)
    return rows


def table_rows():
    text = DEVDOC.read_text()
    return dict(ROW.findall(text.split("### IPC", 1)[1].split("\n## ", 1)[0])) if "### IPC" in text else {}


def lint_ipc():
    before = common.fails
    for shell in sorted(SURFACES.glob("*/shell.qml")):
        name = shell.parent.name
        blocks = surface_blocks(shell.read_text())
        if not any(k == "SurfaceIpc" and t == name for k, t, _ in blocks):
            report("fail", f"{rel(shell)}: no `SurfaceIpc {{ target: \"{name}\" }}`: every surface answers toggle, open, close and state")
        for kind, target, _ in blocks:
            if kind == "IpcHandler" and target != "test":
                report("fail", f"{rel(shell)}: an IpcHandler on \"{target}\": the surface's verbs go in its SurfaceIpc block, test hooks on the target \"test\"")
    for f in list(SURFACES.rglob("*.qml")) + list(PARTS.rglob("*.qml")):
        if f.name == "shell.qml" or f.is_symlink() or "tests" in f.relative_to(REPO).parts:
            continue
        if re.search(r"^\s*(SurfaceIpc|IpcHandler) \{", f.read_text(), re.M):
            report("fail", f"{rel(f)}: IPC outside a surface's shell.qml: put it in its SurfaceIpc block")
    want, have = ipc_rows(), table_rows()
    for target, verbs in want.items():
        if have.get(target) != verbs:
            report("fail", f"docs/DEVELOPING.md, IPC: the row for `{target}` should read: | `{target}` | {verbs} |")
    for target in set(have) - set(want):
        report("fail", f"docs/DEVELOPING.md, IPC: `{target}` is no surface's SurfaceIpc target")
    if common.fails == before:
        report("ok", f"ipc: {len(want)} surfaces answer one shape (SurfaceIpc), DEVELOPING.md's table matches")
