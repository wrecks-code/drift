"""`drift release`: tag the tested state of main as a calendar version.

A release is a tag `vYYYY.MM.DD` (the first of a day) or `vYYYY.MM.DD.N` (the Nth, from 2) on a
commit of `origin/main` whose full `drift test` passed on this machine: the last daily run or
`drift test --fresh` (`drift test --last` says "main <sha> passed"). Anything else is refused, so a
tag always names a tested state; `drift update` on the other machines follows the newest one. It
pushes the tag and writes a short GitHub release (gh) from the merged pull requests' titles since
the release before, as What's new lists them. `--dry-run` says what it would tag and stops.

A release is also what a stranger installs: it needs a full install proof (`tests/install/run.py
--full`, docs/TESTING.md) on Arch and Ubuntu of the files an install goes through (PROOF_PATHS).
"""
import hashlib
import json
import os
import shutil
import subprocess
import time

from .helpers import write_atomic
from .paths import DRIFT_STATE, REPO
from . import update as U

NOTES_MAX = 40  # lines of the GitHub release body; the rest as "and N more"


PROOF = DRIFT_STATE / "install-proof.json"
PROOF_DISTROS = ("arch", "ubuntu")
# What an install, a setup and an uninstall read and run: a proof counts as long as these stay as they were.
PROOF_PATHS = ("README.md", "deps.json", "bin", "hooks", "hypr", "session", "systemd", "config", "theming", "tests/install")


def proof_files(repo, rev):
    """One hash over the files of PROOF_PATHS in commit `rev`, whatever commit holds them."""
    return hashlib.sha256(U.out(repo, "ls-tree", "-r", rev, "--", *PROOF_PATHS).encode()).hexdigest()


def proofs(path=None):
    try:
        found = json.loads((path or PROOF).read_text())
        return found if isinstance(found, dict) else {}
    except (OSError, ValueError):
        return {}


def note_proof(distro, files, path=None):
    """A full install proof without a FAIL on `distro`."""
    write_atomic(path or PROOF, json.dumps({**proofs(path), distro: {"files": files, "day": time.strftime("%Y-%m-%d")}}, indent=1) + "\n")


def name_for(tags, day):
    """The tag for a release on `day` (a time.struct_time or (y, m, d)) next to the tags there are."""
    y, m, d = tuple(day)[:3]
    base = f"v{y:04d}.{m:02d}.{d:02d}"
    taken = set(tags)
    if base not in taken:
        return base
    n = 2
    while f"{base}.{n}" in taken:
        n += 1
    return f"{base}.{n}"


def notes(entries):
    lines = [f"- {e}" for e in entries[:NOTES_MAX]]
    if len(entries) > NOTES_MAX:
        lines.append(f"- and {len(entries) - NOTES_MAX} more")
    return "\n".join(lines) or "No pull requests, only commits merged by hand."


def plan(repo=REPO, day=None, fetch=True):
    """{"refused": why} or {"commit", "tag", "previous", "entries", "already"}: what `drift release` does."""
    from . import testing
    if fetch:
        code, _, err = U.git(repo, "fetch", "--tags", "--quiet", "origin", timeout=90)
        if code:
            return {"refused": "Could not reach origin: " + (err.splitlines() or ["git fetch failed"])[-1]}
    state = testing.daily_state()
    line = testing.daily_line(state)
    if not line:
        return {"refused": "No full test recorded here: run `drift test --fresh` first"}
    if not state.get("passed"):
        return {"refused": f"No release of a failed state ({line[1]})"}
    commit = U.out(repo, "rev-parse", "--verify", "--quiet", f"{state['commit']}^{{commit}}")
    if not commit:
        return {"refused": f"The tested commit {state['commit'][:10]} is not in this checkout (`drift git fetch`)"}
    if state.get("tree") and U.out(repo, "rev-parse", f"{commit}^{{tree}}") != state["tree"]:
        return {"refused": f"The test record of {commit[:10]} names other code: run `drift test --fresh` again"}
    if U.git(repo, "merge-base", "--is-ancestor", commit, "origin/main")[0] != 0:
        return {"refused": f"The tested commit {commit[:10]} is not on origin/main"}
    tags = [t for t in U.out(repo, "tag", "-l", "v*").splitlines() if U.tag_key(t)]
    here = [t for t in U.out(repo, "tag", "--points-at", commit).splitlines() if U.is_calendar(t)]
    if here:
        return {"commit": commit, "tag": max(here, key=U.tag_key), "already": True, "previous": "", "entries": []}
    previous = U.newest_tag([t for t in tags if U.is_calendar(t)]) or U.newest_tag(tags) or ""
    if previous and U.git(repo, "merge-base", "--is-ancestor", previous, commit)[0] != 0:
        return {"refused": f"The tested commit {commit[:10]} is older than the newest release {previous}: "
                           "run `drift test --fresh` on the newest main"}
    files, seen = proof_files(repo, commit), proofs()
    unproven = [d for d in PROOF_DISTROS if (seen.get(d) or {}).get("files") != files]
    if unproven:
        return {"refused": f"No full install proof of this code on {' and '.join(unproven)}: run `tests/install/run.py --full` first"}
    log = U.out(repo, "log", "--first-parent", f"--format={U.LOG_FORMAT}", f"{previous}..{commit}" if previous else commit)
    entries, _ = U.whats_new(log)
    return {"commit": commit, "tag": name_for(tags, day or time.localtime()), "previous": previous,
            "entries": entries, "already": False}


def on_github(repo):
    return "github.com" in U.out(repo, "remote", "get-url", "origin")


def release(repo=REPO, dry_run=False):
    p = plan(repo)
    if p.get("refused"):
        print(f"FAIL  {p['refused']}")
        return 1
    if p["already"]:
        print(f"ok    {p['commit'][:10]} is already released as {U.version_name(p['tag'])}")
        return 0
    name = U.version_name(p["tag"])
    since = f" since {U.version_name(p['previous'])}" if p["previous"] else ""
    print(f"{'would tag' if dry_run else 'tag'}  {p['tag']} on {p['commit'][:10]}, {len(p['entries'])} change(s){since}")
    for e in p["entries"][:NOTES_MAX]:
        print(f"  - {e}")
    if dry_run:
        return 0
    code, _, err = U.git(repo, "tag", "-a", p["tag"], "-m", f"Drift {name}", p["commit"])
    if code:
        print(f"FAIL  git tag: {U.tail(err)}")
        return 1
    # Only the tag: the pre-push hook tests no tag (its commit passed already).
    code, _, err = U.git(repo, "push", "--quiet", "origin", f"refs/tags/{p['tag']}", timeout=120)
    if code:
        U.git(repo, "tag", "-d", p["tag"])
        print(f"FAIL  git push of {p['tag']}: {U.tail(err)}")
        return 1
    print(f"ok    pushed {p['tag']}")
    if not on_github(repo) or os.environ.get("DRIFT_RELEASE_GH") == "0":
        return 0
    if not shutil.which("gh"):
        print("WARN  no gh: the tag is pushed, the GitHub release is not written")
        return 0
    # needs-exempt: only the machine that releases (the overview's) runs it, and it goes on without gh.
    r = subprocess.run(["gh", "release", "create", p["tag"], "--verify-tag", "--title", f"Drift {name}",
                        "--notes", notes(p["entries"])], cwd=repo, capture_output=True, text=True, timeout=120)
    if r.returncode:
        print(f"WARN  gh release create: {U.tail(r.stderr)} (the tag is pushed)")
        return 0
    print(f"ok    GitHub release {r.stdout.strip()}")
    return 0


def release_cmd(rest):
    return release(dry_run="--dry-run" in rest)
