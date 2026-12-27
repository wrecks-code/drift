"""`drift settings sync`: the shared settings (every key no part names in its part.json
`machineKeys`) in a private git repo of the user's own, so two machines keep one look.

  drift settings sync --setup <git url>   clone the repo (once per machine), then sync
  drift settings sync                     stamp, fetch, merge per key, push, then write and apply
  drift settings sync --status [--json]   the last sync: when, a problem, the conflicts
  drift settings sync --use-other <key>   a conflict's other value here, then sync (it is newer now)
  drift settings sync --dismiss <key>     a conflict off the list, the kept value stays

The repo holds one file, shared.json: per "store.key" {"value", "at", "machine"}, or {"removed":
true, "at", "machine"} for a key put back to its default. `at` is when the key last changed where
it changed (changed.json, `drift settings stamp`).

The merge, key by key: the newer change wins; at equal times the repo's (so the first machine to
sync seeds the second). Both sides changed since the last sync, to different values: a conflict;
the newer still wins, and `--status` lists it with both values. Machine keys are never read or
written. The order keeps a failed sync harmless: the merged result is pushed first (a push that
lost a race fetches and merges once more), and only then is settings.json written, the file before
kept as a version (`drift settings restore 1` undoes the sync), the keys dated as the repo had
them, and `drift apply --if-changed` run. No network, a refused push, a file that does not parse:
settings.json stays as it is and `--status` says why."""
import json
import socket
import subprocess
import time
from pathlib import Path

from .common import git_env, report
from .helpers import write_atomic
from .paths import DRIFT_SETTINGS, DRIFT_STATE, LIVE
from .settings import (changed_file, drift_lock, flat_store, is_machine, keep_version, load_store, machine_keys,
                       read_changed, same, split_store, date_changes, write_settings)

SYNC = DRIFT_STATE / "sync"
FILE = "shared.json"
BRANCH = "main"
TRIES = 2
# The commits are the sync's, not the user's: no name or address of theirs goes into the repo.
IDENTITY = ["-c", "user.name=drift sync", "-c", "user.email=drift-sync@localhost"]


def git(repo, *args, timeout=60):
    try:
        r = subprocess.run(["git", "-C", str(repo), *IDENTITY, *args], capture_output=True, text=True, timeout=timeout,
                           env=git_env(GIT_TERMINAL_PROMPT="0"))
        return r.returncode, (r.stdout + r.stderr).strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        return 99, str(e)


def status_file(root=None):
    return Path(root or SYNC) / "status.json"


def read_status(root=None):
    try:
        d = json.loads(status_file(root).read_text())
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def write_status(root, **fields):
    d = {**read_status(root), **fields}
    write_atomic(status_file(root), json.dumps(d, indent=1, ensure_ascii=False, sort_keys=True) + "\n")
    return d


def split_key(k):
    sid, _, key = k.partition(".")
    return sid, key


def shared_key(k, machine):
    sid, key = split_key(k)
    return bool(key) and not is_machine(sid, key, machine)


def entry(present, value, at, who):
    return {"value": value, "at": at, "machine": who} if present else {"removed": True, "at": at, "machine": who}


def side(e):
    """An entry's state as (present, value)."""
    return (False, None) if e.get("removed") else (True, e.get("value"))


def differs(a, b):
    return a[0] != b[0] or (a[0] and not same(a[1], b[1]))


def merge(local, at, remote, last, me, machine):
    """(the repo's next shared.json, {key: entry this machine takes}, conflicts). `local`: this
    machine's shared keys {key: value}; `at`: changed.json's times; `remote`: shared.json; `last`:
    when this machine last synced."""
    out, take, conflicts = {}, {}, []
    keys = {k for k in set(local) | set(remote) | set(at) if shared_key(k, machine)}
    for k in sorted(keys):
        mine_at = at.get(k, 0)
        mine = (k in local, local.get(k))
        r = remote.get(k)
        if not isinstance(r, dict) or not isinstance(r.get("at"), (int, float)):
            # Not in the repo yet: ours goes up (a key never set here has nothing to send).
            if mine[0] or mine_at > 0:
                out[k] = entry(*mine, mine_at, me)
            continue
        theirs = side(r)
        both = mine_at > last and r["at"] > last and differs(mine, theirs)
        if r["at"] >= mine_at:
            out[k] = r
            if differs(mine, theirs):
                take[k] = r
        else:
            out[k] = entry(*mine, mine_at, me)
        if both:
            conflicts.append({"key": k, "mine": mine[1] if mine[0] else None, "theirs": theirs[1] if theirs[0] else None,
                              "kept": "theirs" if r["at"] >= mine_at else "mine", "from": r.get("machine", "")})
    return out, take, conflicts


def apply_take(store, take):
    """settings.json's object with the keys taken from the repo."""
    new = json.loads(json.dumps(store))
    for k, e in take.items():
        sid, key = split_key(k)
        present, value = side(e)
        group = new.get(sid) if isinstance(new.get(sid), dict) else {}
        if present:
            group[key] = value
        else:
            group.pop(key, None)
        if group:
            new[sid] = group
        else:
            new.pop(sid, None)
    return new


def date_as(path, folder, times):
    """changed.json after a sync wrote: the keys taken dated as the repo had them, so they don't
    count as new changes of this machine."""
    f = changed_file(path, folder)
    with drift_lock(f.parent / ".changed.lock"):
        d = read_changed(path, folder)
        if d is None:
            return
        d["at"].update(times)
        write_atomic(f, json.dumps(d, indent=1, ensure_ascii=False, sort_keys=True) + "\n")


def remote_file(repo):
    code, out = git(repo, "show", f"origin/{BRANCH}:{FILE}")
    if code:
        # An empty repo, or one without the file yet.
        has = git(repo, "rev-parse", "--verify", "-q", f"origin/{BRANCH}")[0] == 0
        return ({}, None) if not has or "does not exist" in out or "exists on disk, but not in" in out else (None, out)
    try:
        d = json.loads(out)
    except ValueError:
        return None, f"{FILE} in the repo does not parse"
    return (d, None) if isinstance(d, dict) else (None, f"{FILE} in the repo is no object")


def push(repo, merged, me):
    """Commit and push shared.json from origin's tip; (ok, why)."""
    has = git(repo, "rev-parse", "--verify", "-q", f"origin/{BRANCH}")[0] == 0
    if has:
        git(repo, "checkout", "-q", "-B", BRANCH, f"origin/{BRANCH}")
    else:
        git(repo, "checkout", "-q", "--orphan", BRANCH)
    write_atomic(repo / FILE, json.dumps(merged, indent=1, ensure_ascii=False, sort_keys=True) + "\n")
    git(repo, "add", FILE)
    code, out = git(repo, "commit", "-q", "-m", f"settings from {me}")
    if code and "nothing to commit" not in out:
        return False, out
    code, out = git(repo, "push", "-q", "origin", f"{BRANCH}:{BRANCH}")
    return code == 0, out


def sync(path=None, folder=None, root=None, me=None, now=None, apply_after=None):
    """One sync; 0 when it ran (with or without changes), 1 when it failed (settings.json untouched),
    3 when no repo is set up."""
    path = Path(path or DRIFT_SETTINGS)
    # The versions and changed.json beside a --file, never the real ones.
    folder = Path(folder) if folder else changed_file(path).parent
    root = Path(root or SYNC)
    repo = root / "repo"
    me = me or socket.gethostname()
    now = time.time() if now is None else now
    if not (repo / ".git").exists():
        return 3

    def failed(why):
        write_status(root, tried=now, problem=why)
        report("FAIL", f"settings sync: {why}")
        return 1

    machine = machine_keys()
    for _ in range(TRIES):
        code, out = git(repo, "fetch", "-q", "origin")
        if code:
            return failed(f"could not fetch: {out.splitlines()[-1] if out else code}")
        remote, problem = remote_file(repo)
        if problem:
            return failed(problem)
        at = date_changes(path, folder)
        store, problem = load_store(path)
        if at is None or store is None:
            return failed(f"settings.json {problem or 'is missing'}")
        shared, _ = split_store(store, machine)
        last = read_status(root).get("at", 0)
        merged, take, conflicts = merge(flat_store(shared), at, remote, last, me, machine)
        if merged == remote:
            break
        ok, out = push(repo, merged, me)
        if ok:
            break
    else:
        return failed(f"could not push: {out.splitlines()[-1] if out else 'refused'}")
    if take:
        old = path.read_text() if path.exists() else ""
        if old:
            keep_version(old, folder=folder, gap=0)
        write_settings(apply_take(store, take), path, folder)
        date_as(path, folder, {k: e["at"] for k, e in take.items()})
        if apply_after if apply_after is not None else (LIVE and path == DRIFT_SETTINGS):
            from .apply import apply
            apply(reload=True, if_changed=True)
    known = read_status(root).get("conflicts", [])
    write_status(root, at=now, tried=now, problem="", took=len(take), conflicts=(known + conflicts)[-20:])
    report("ok", f"settings sync: {len(take)} taken from the repo" + (f", {len(conflicts)} changed on both sides" if conflicts else ""))
    return 0


def forget(key, root=None):
    """The conflict of `key` off the status's list; it, or None when none is listed."""
    s = read_status(root)
    found = next((c for c in s.get("conflicts", []) if c.get("key") == key), None)
    if found:
        write_status(root, conflicts=[c for c in s["conflicts"] if c.get("key") != key])
    return found


def use_other(key, path=None, root=None, **kw):
    """A conflict's value that lost, here: written (and so dated now), then a sync sends it."""
    path = Path(path or DRIFT_SETTINGS)
    c = forget(key, root)
    if not c:
        report("FAIL", f"no conflict listed for {key}")
        return 2
    store, problem = load_store(path)
    if store is None:
        report("FAIL", f"settings.json {problem}")
        return 1
    other = c["theirs"] if c.get("kept") == "mine" else c["mine"]
    e = {"removed": True} if other is None else {"value": other}
    write_settings(apply_take(store, {key: e}), path, changed_file(path).parent)
    return sync(path, root=root, **kw)


def setup(url, root=None, **kw):
    root = Path(root or SYNC)
    repo = root / "repo"
    if (repo / ".git").exists():
        report("FAIL", f"settings sync is set up already ({repo}); remove that folder to start again")
        return 2
    root.mkdir(parents=True, exist_ok=True)
    try:
        r = subprocess.run(["git", "clone", "-q", url, str(repo)], capture_output=True, text=True, timeout=120,
                           env=git_env(GIT_TERMINAL_PROMPT="0"))
    except (OSError, subprocess.TimeoutExpired) as e:
        report("FAIL", f"could not clone {url}: {e}")
        return 1
    if r.returncode:
        report("FAIL", f"could not clone {url}: {(r.stdout + r.stderr).strip()[-300:]}")
        return 1
    return sync(root=root, **kw)


def sync_cmd(rest, path=None):
    """drift settings sync [--setup URL | --status [--json]]."""
    if rest[:1] == ["--setup"]:
        if len(rest) < 2:
            report("FAIL", "drift settings sync --setup <git url of a private repo>")
            return 2
        return setup(rest[1], path=path)
    if rest[:1] in (["--use-other"], ["--dismiss"]):
        if len(rest) < 2:
            report("FAIL", f"drift settings sync {rest[0]} <store.key>")
            return 2
        if rest[0] == "--dismiss":
            return 0 if forget(rest[1]) else 2
        return use_other(rest[1], path)
    if rest[:1] == ["--status"]:
        s = read_status()
        if "--json" in rest:
            print(json.dumps({"setUp": (SYNC / "repo/.git").exists(), **s}, indent=1, ensure_ascii=False))
        elif not (SYNC / "repo/.git").exists():
            print("not set up: drift settings sync --setup <git url of a private repo>")
        else:
            print(f"last sync: {time.strftime('%Y-%m-%d %H:%M', time.localtime(s['at'])) if s.get('at') else 'never'}"
                  + (f"\nproblem: {s['problem']}" if s.get("problem") else ""))
            for c in s.get("conflicts", []):
                print(f"changed on both: {c['key']}: kept {c['kept']} ({json.dumps(c['mine'])} here, {json.dumps(c['theirs'])} from {c.get('from') or 'the other'})")
        return 0
    code = sync(path)
    if code == 3:
        report("ok", "settings sync is not set up (drift settings sync --setup <git url>)")
        return 0
    return code
