"""`drift lint`: docs/NETWORK.md against the code. Every host the code names in an address outside a
comment is in the first column of one of the page's tables, and the page's tables name no host the
code no longer has. So a new request, or a new link the code opens, can't come in unnoticed.

Not addresses the code uses, by what they are, not by name: a comment, an XML or JSON namespace
(`$schema`, a `.dtd`), an example in an empty text field (`placeholderText`), a licence text, this
computer itself (127.…). Tests,
docs and the CI workflows are not what runs on a desktop."""
import re

from . import common
from .common import report

HOST = re.compile(r"https?://([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+)")
# The one request without an address in front of it: a ping of a fixed address.
PINGED = re.compile(r"\bping\b[^\n]*?\b(\d{1,3}(?:\.\d{1,3}){3})\b")
NO_ADDRESS = re.compile(r'"\$schema": "[^"]*"|placeholderText: "[^"]*"|https?://\S+\.dtd\b|^Documentation=.*$', re.M)
NOT_RUN = ("docs", "tests", ".github")
NOT_CODE = (".md", ".svg", ".LICENSE", "LICENSE", "NOTICE")
NAMED = re.compile(r"`((?:[A-Za-z0-9-]+\.)+[A-Za-z0-9-]+)`")


def hosts_in(text):
    """The hosts `text` (code without its comments) names in an address."""
    text = NO_ADDRESS.sub("", text)
    return {h for h in HOST.findall(text) + PINGED.findall(text) if not h.startswith("127.")}


def page_hosts(page):
    """The hosts in the first column of the page's tables."""
    rows = [l for l in page.splitlines() if l.startswith("|")]
    return {h for l in rows for h in NAMED.findall(l.split("|")[1])}


def network_problems(code, page):
    """`code`: {file: its hosts}; `page`: docs/NETWORK.md's text."""
    named = page_hosts(page)
    out = [f"{f}: {h} is in no table of docs/NETWORK.md (say when it is asked, what is sent and how to switch it off)"
           for f, hosts in sorted(code.items()) for h in sorted(hosts - named)]
    used = set().union(*code.values()) if code else set()
    return out + [f"docs/NETWORK.md: no code names {h} any more" for h in sorted(named - used)]


def lint_network(repo, files, read_text, code_only):
    before = common.fails
    code = {}
    for f in files:
        r = f.relative_to(repo)
        if r.parts[0] in NOT_RUN or f.name.endswith(NOT_CODE) or f.is_symlink() or not f.is_file():
            continue
        hosts = hosts_in(code_only(f, read_text(f, errors="replace")))
        if hosts:
            code[str(r)] = hosts
    for problem in network_problems(code, (repo / "docs/NETWORK.md").read_text()):
        report("FAIL", problem)
    if common.fails == before:
        report("ok", f"network: every host the code names is in docs/NETWORK.md ({len(set().union(*code.values()))}), and none more")
