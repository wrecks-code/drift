"""Words that must not leave this machine: `drift deny`, `drift gh`, the git hooks and `drift lint`.

The list is ~/.config/drift/deny-words, written by hand and never committed: names, addresses, host
names, serial numbers. One entry a line, matched in any case and as part of a longer word; a line in
/slashes/ is a regular expression; `#` starts a comment. Without the file nothing is checked.

What reads it: lint (every file of the tree and its name), pre-commit (who the commit is by),
commit-msg (its message), pre-push (author, message and added lines of every commit the push would
publish), `drift gh` (the texts of an issue or a pull request before gh sends them) and `drift
doctor` (who commits here). A hit is named by the list's line, not by the word: the output may end
up in a public place itself.

pre-push also refuses a branch that shares no commit with the remote's main, list or no list: a
checkout whose origin now is another repository would publish its whole history there."""
import os
import re
import subprocess
import sys
from pathlib import Path

from .common import git_env, rel, report
from .paths import DRIFT_CONFIG, REPO

# A shorter word turns up in the bytes of a picture by chance.
BINARY_MIN = 6
# What gh takes a text from: the option, then a file ("-": stdin).
TEXT_FILES = ("-F", "--body-file", "--notes-file")


def list_path():
    return Path(os.environ.get("DRIFT_DENY_WORDS") or DRIFT_CONFIG / "deny-words")


class Words:
    """The list: `entries` [(its line number, compiled pattern, the plain word or None)]."""

    def __init__(self, text):
        self.entries, self.broken = [], []
        for n, line in enumerate(text.splitlines(), 1):
            word = line.strip()
            if not word or word.startswith("#"):
                continue
            pattern = word[1:-1] if len(word) > 2 and word[0] == word[-1] == "/" else None
            try:
                self.entries.append((n, re.compile(pattern or re.escape(word), re.I), None if pattern else word))
            except re.error as e:
                self.broken.append(f"line {n}: {e}")

    def __bool__(self):
        return bool(self.entries)

    def lines(self, text):
        """[(line of `text`, line of the list)] for every entry found."""
        found = [(n, p) for n, p, _ in self.entries if p.search(text)]
        return [(i, n) for i, line in enumerate(text.splitlines(), 1) for n, p in found if p.search(line)] if found else []

    def in_bytes(self, data):
        """The list's lines whose plain word is in a file that is no text."""
        low = data.lower()
        return [n for n, _, word in self.entries if word and len(word) >= BINARY_MIN and word.lower().encode() in low]


def load():
    """The list, or None when this machine has none."""
    try:
        return Words(list_path().read_text())
    except OSError:
        return None


def named(n):
    return f"line {n} of {rel(list_path())}"


def text_problems(words, text, name):
    return [f"{name}:{i}: {named(n)}" for i, n in words.lines(text)]


def file_problems(words, files):
    """Every hit in the files' names and contents, as lines for a report."""
    out = []
    for f in files:
        out += [f"{rel(f)}: its name: {named(n)}" for _, n in words.lines(rel(f))]
        if f.is_symlink() or not f.is_file():
            continue
        data = f.read_bytes()
        try:
            text = data.decode()
        except UnicodeDecodeError:
            out += [f"{rel(f)}: {named(n)}" for n in words.in_bytes(data)]
            continue
        out += text_problems(words, text, rel(f))
    return out


def lint_deny_words(files):
    words = load()
    if words is None:
        return
    for b in words.broken:
        report("FAIL", f"{rel(list_path())}: {b}")
    bad = file_problems(words, files)
    for b in bad:
        report("FAIL", f"a word that must not leave this machine: {b}")
    if not bad and not words.broken:
        report("ok", f"no word of {rel(list_path())} in the tree ({len(words.entries)} entries)")


def git(repo, *args, timeout=60):
    r = subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, errors="replace", timeout=timeout, env=git_env())
    return r.returncode, r.stdout


def identity_problems(words, repo=REPO, env=None):
    """Who a commit made now would be by. `env`: a hook's environment (`git commit --author` and
    GIT_AUTHOR_EMAIL arrive there)."""
    out = []
    for role in ("AUTHOR", "COMMITTER"):
        r = subprocess.run(["git", "-C", str(repo), "var", f"GIT_{role}_IDENT"], capture_output=True, text=True, env=env)
        who = r.stdout.strip().rsplit(" ", 2)[0]
        out += [f"the {role.lower()}'s name or address: {named(n)}" for _, n in words.lines(who)]
    return out


def commit_problems(words, repo, commits):
    """Author, committer, message and added lines of each commit."""
    out = []
    for sha in commits:
        _, head = git(repo, "show", "-s", "--format=%an <%ae>%n%cn <%ce>%n%B", sha)
        hits = {n for _, n in words.lines(head)}
        if not hits:
            _, diff = git(repo, "show", "--format=", "--unified=0", "--no-color", "--no-ext-diff", sha)
            hits = {n for _, n in words.lines("\n".join(x[1:] for x in diff.splitlines() if x.startswith("+")))}
        out += [f"commit {sha[:10]}: {named(n)}" for n in sorted(hits)]
        if len(out) >= 10:
            return out + ["(and more)"]
    return out


def push_problems(url, tips, repo=REPO, words=None):
    """What speaks against pushing the commits `tips` to `url`. It asks the remote what it has: the
    remote-tracking branches are of whatever repository was there at the last fetch."""
    code, listed = git(repo, "ls-remote", "--heads", "--tags", url)
    if code != 0:
        return []  # The push itself says that the remote does not answer.
    def has(sha):
        return git(repo, "cat-file", "-e", f"{sha}^{{commit}}")[0] == 0

    refs = dict(reversed(line.split("\t")) for line in listed.splitlines() if "\t" in line)
    main = refs.get("refs/heads/main")
    if main and not has(main):
        git(repo, "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", url, "refs/heads/main")
    out = []
    for tip in tips:
        if main and has(main) and git(repo, "merge-base", main, tip)[0] != 0:
            out.append(f"{tip[:10]} shares no commit with main of {url}: that is another repository's history. "
                       "Check `git remote -v`")
            continue
        if words:
            known = [f"^{sha}" for sha in set(refs.values()) if has(sha)]
            _, new = git(repo, "rev-list", tip, *known)
            out += commit_problems(words, repo, new.split())
    return out


def gh_texts(argv, stdin):
    """(name, text) of everything gh would send: its arguments and the files they name."""
    out = [("the command line", " ".join(argv))]
    for i, a in enumerate(argv):
        option, eq, value = a.partition("=")
        if option in TEXT_FILES and (eq or argv[i + 1:]):
            name = value if eq else argv[i + 1]
            out.append(("stdin", stdin) if name == "-" else (name, Path(name).read_text(errors="replace")))
    return out


def refuse(problems):
    for p in problems:
        print(f"FAIL  {p}", file=sys.stderr)
    return 1 if problems else 0


def gh_cmd(argv):
    """`drift gh <args>`: gh, once no listed word is in what it would send."""
    words = load()
    piped = sys.stdin.read() if any(a == "-" or a.endswith("=-") for a in argv) else None
    if words:
        problems = [p for name, text in gh_texts(argv, piped or "") for p in text_problems(words, text, name)]
        if problems:
            print("drift gh: not sent", file=sys.stderr)
            return refuse(problems)
    # needs-exempt: only who works on Drift's issues runs `drift gh`.
    return subprocess.run(["gh", *argv], input=piped, text=True).returncode


def deny_cmd(files, identity=False, push=None):
    words = load()
    if push:
        tips = [f[1] for f in (line.split() for line in sys.stdin) if len(f) == 4 and f[1].strip("0")]
        return refuse(push_problems(push, list(dict.fromkeys(tips)), words=words))
    if words is None:
        return 0
    if identity:
        problems = identity_problems(words)
        if problems:
            print("Set another one for this checkout: git config user.name … and git config user.email …", file=sys.stderr)
        return refuse(problems)
    problems = []
    for name in files or ["-"]:
        problems += text_problems(words, sys.stdin.read() if name == "-" else Path(name).read_text(errors="replace"), "stdin" if name == "-" else name)
    return refuse(problems)
