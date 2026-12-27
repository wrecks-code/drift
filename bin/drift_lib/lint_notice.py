"""`drift lint`: every file that is not Drift's own work has its line in NOTICE.md.

A file needs one when it sits in a `lib/` folder, when it carries somebody's copyright line or a
"Modelled on <project>" in its head, or when it is a picture, a sound or a font (nothing in it says
where it is from). NOTICE.md names it by its path, or its folder with a slash at the end. A path
NOTICE.md names and the tree no longer has is a FAIL too."""
import re

from . import common
from .common import report, run
from .paths import REPO

MEDIA = (".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg", ".mp4", ".webm", ".wav", ".ogg", ".mp3", ".flac",
         ".opus", ".ttf", ".otf", ".woff", ".woff2", ".ico")
# How far into a file its head goes.
HEAD = 4000
FOREIGN = re.compile(r"copyright\s+(?:\(c\)|©|\d{4})|©\s*\d{4}|\(c\)\s*\d{4}|Modelled on \w+ ?\(", re.I)
NAMED = re.compile(r"`([\w./-]+/[\w./-]*)`")
OWN = ("LICENSE", "NOTICE.md")


def needs_notice(name, head):
    parts = name.split("/")
    return name.lower().endswith(MEDIA) or "lib" in parts[:-1] or bool(FOREIGN.search(head))


def problems(files, notice):
    """[text] for {path: its first characters} against NOTICE.md's text."""
    named = set(NAMED.findall(notice))
    folders = tuple(n for n in named if n.endswith("/"))
    out = [f"{name}: not Drift's own (or a picture, sound or font), and NOTICE.md does not name it"
           for name, head in sorted(files.items())
           if name not in OWN and needs_notice(name, head) and name not in named and not name.startswith(folders)]
    return out + [f"NOTICE.md: names {n}, which is not in the tree" for n in sorted(named)
                  if not (n in files or n.endswith("/") and any(f.startswith(n) for f in files))]


def lint_notice():
    code, out = run(["git", "-C", str(REPO), "ls-files"])
    if code != 0:
        return
    before = common.fails
    if not (REPO / "LICENSE").is_file():
        report("FAIL", "no LICENSE: without one nobody may use the code")
    files = {}
    for name in out.splitlines():
        f = REPO / name
        if f.is_file() and not f.is_symlink():
            with f.open("rb") as fd:
                files[name] = fd.read(HEAD).decode("utf-8", "replace")
    for p in problems(files, (REPO / "NOTICE.md").read_text()):
        report("FAIL", p)
    if common.fails == before:
        report("ok", "notices: every file from another project, picture and sound is in NOTICE.md")
