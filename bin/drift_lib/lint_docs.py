"""Docs checks of `drift lint`: every relative link in the repo's Markdown resolves (file and
heading), no page under docs/ is over 30 KB, a part with a service, helpers or files of its own has
a README, and a widget's popout file is `Popout.qml` (a second one `<What>Popout.qml`). A part's
README follows one outline (`readme_outline_problems`)."""
import re
import subprocess

from . import common
from .common import rel, report
from .paths import PARTS, REPO
from .registry import all_parts

PAGE_MAX = 30 * 1024
LINK = re.compile(r"\]\(([^)\s]*)\)")
# A part's README: the part's name as H1, "Reference for `parts/<id>/`" as its first line, a
# line or two on what it is, then only these H2s, in this order (one with nothing to say is left
# out); anything finer is an H3 under one of them. A paragraph or list item stays under PARA_MAX.
OUTLINE = ("Settings", "Keys", "Files and units", "Programs", "Tests", "Decisions")
PARA_MAX = 1000
POPOUT_BLOCK = re.compile(r"\bpopout\s*:\s*Component\s*\{")


def slug(heading):
    """GitHub's anchor for a heading."""
    h = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading.strip().lower())
    h = re.sub(r"[`*_]", "", h)
    return re.sub(r"[^\w\- ]", "", h).replace(" ", "-")


def anchors(text):
    out, seen, fence = set(), {}, False
    for line in text.split("\n"):
        if line.startswith("```"):
            fence = not fence
        m = re.match(r"^#{1,6} (.*)", line)
        if m and not fence:
            s = slug(m.group(1))
            n = seen.get(s, 0)
            seen[s] = n + 1
            out.add(s if n == 0 else f"{s}-{n}")
        out.update(re.findall(r'<a (?:name|id)="([^"]+)"', line))
    return out


def markdown_files():
    r = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "*.md"], cwd=REPO, capture_output=True, text=True)
    return [REPO / f for f in r.stdout.split()]


def link_problems(files):
    """[(file, link, why)] for relative links that lead nowhere; http(s), mailto and the like are
    not followed. Links inside code (between backticks) are text, not links."""
    cache, bad = {}, []
    for f in files:
        text = re.sub(r"```.*?```", "", f.read_text(errors="ignore"), flags=re.S)
        text = re.sub(r"`[^`\n]*`", "", text)
        for url in LINK.findall(text):
            if url == "" or re.match(r"^[a-z][a-z0-9+.-]*:", url):
                continue
            path, _, anchor = url.partition("#")
            target = (f.parent / path).resolve() if path else f
            if not target.exists():
                bad.append((f, url, "no such file"))
                continue
            if anchor and target.suffix == ".md":
                if target not in cache:
                    cache[target] = anchors(target.read_text(errors="ignore"))
                if anchor not in cache[target]:
                    bad.append((f, url, "no such heading"))
    return bad


def popout_name_problems(folder):
    """The folder's own types a widget's `popout: Component { }` blocks put up (the block's root,
    when it is a file of the folder): each is `Popout` or `<What>Popout`, and one of them is `Popout`."""
    widget = folder / "Widget.qml"
    if not widget.is_file():
        return []
    src = widget.read_text(errors="ignore")
    names = []
    for m in POPOUT_BLOCK.finditer(src):
        depth, i = 0, m.end() - 1
        for j in range(i, len(src)):
            depth += {"{": 1, "}": -1}.get(src[j], 0)
            if depth == 0:
                break
        root = re.search(r"\b([A-Z][\w.]*)\s*\{", src[m.end():j])
        n = root.group(1) if root else ""
        if (folder / f"{n}.qml").is_file() and n not in names:
            names.append(n)
    bad = [f"{n}.qml is a popout: name it Popout.qml (a second one <What>Popout.qml)" for n in names if not n.endswith("Popout")]
    if names and not bad and "Popout" not in names:
        bad.append(f"its popout files ({', '.join(n + '.qml' for n in names)}) have no Popout.qml")
    return bad


def readme_outline_problems(p, text):
    """What keeps a part's README from the outline (OUTLINE, PARA_MAX); [] when it follows it."""
    out = []
    lines = text.splitlines()
    if not lines or lines[0] != f"# {p['name']}":
        out.append(f"the first line is the part's name as H1: \"# {p['name']}\"")
    first = next((l for l in lines[1:] if l.strip()), "")
    if not first.startswith(f"Reference for `parts/{p['id']}/`"):
        out.append(f"the line after the H1 starts \"Reference for `parts/{p['id']}/`\"")
    heads = [l[3:].strip() for l in lines if l.startswith("## ")]
    wrong = [h for h in heads if h not in OUTLINE]
    if wrong:
        out.append(f"H2 {', '.join(repr(h) for h in wrong)}: the H2s are {', '.join(OUTLINE)} (finer ones are H3s)")
    elif heads != sorted(heads, key=OUTLINE.index) or len(set(heads)) != len(heads):
        out.append(f"the H2s come once each, in the outline's order: {', '.join(OUTLINE)}")
    code = False
    for n, line in enumerate(lines, 1):
        if line.startswith("```"):
            code = not code
        elif not code and not line.startswith("|") and len(line) > PARA_MAX:
            out.append(f"line {n}: a paragraph of {len(line)} characters (at most {PARA_MAX}: cut it into paragraphs or a list)")
    return out


def lint_doc_pages(reg):
    before = common.fails
    files = markdown_files()
    for f, url, why in link_problems(files):
        report("FAIL", f"{rel(f)}: link {url}: {why}")
    for f in sorted((REPO / "docs").glob("*.md")):
        size = f.stat().st_size
        if size > PAGE_MAX:
            report("FAIL", f"{rel(f)}: {size // 1024} KB; a page under docs/ stays under 30 KB (split it by topic)")
    for p in all_parts(reg):
        folder = PARTS / p["id"]
        own = [k for k in ("service", "helpers", "files") if p.get(k)]
        if own and folder.is_dir() and not (folder / "README.md").is_file():
            report("FAIL", f"{rel(folder)}: has {', '.join(own)} in part.json but no README.md")
        if (folder / "README.md").is_file():
            for problem in readme_outline_problems(p, (folder / "README.md").read_text()):
                report("FAIL", f"{rel(folder / 'README.md')}: {problem} (docs/PARTS.md → Reference per part)")
        if p.get("kind") == "widget":
            for problem in popout_name_problems(folder):
                report("FAIL", f"{rel(folder)}: {problem}")
    if common.fails == before:
        report("ok", f"docs: {len(files)} Markdown files, every link resolves; pages under 30 KB; READMEs in the outline, popout names in place")
