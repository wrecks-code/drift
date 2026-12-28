"""`drift show`: this worktree's code on the desktop at once, uncommitted edits too; `--back` takes
it away again.

The desktop's checkout goes to a commit of the working copy as it is (a snapshot no branch holds), and
the surfaces whose files differ restart: the steps of `drift update` without its doctor run. One that
does not come up takes the desktop back by itself. Once the code is on main, the same command puts the
desktop's own branch there, and nothing is left to take back.

What could leave a person without a desktop (testing.CAREFUL) is not shown before it is on main: its
tests run in the push gate."""
import json
from pathlib import Path

from . import update as U
from .helpers import write_atomic
from .install import linked_checkout
from .paths import DRIFT_STATE, REPO

SHOWN = DRIFT_STATE / "shown.json"
REF = "refs/drift/show"  # keeps the snapshot from git's clean-up
LEFT_OUT = ("doctor", "deps", "session")


def shown(desk):
    """{"branch", "from"} while the desktop shows a change, else {}."""
    try:
        data = json.loads(SHOWN.read_text())
    except (OSError, ValueError):
        return {}
    return data if data.get("repo") == str(desk) and data.get("at") == U.out(desk, "rev-parse", "HEAD") else {}


def snapshot(work):
    """The commit of the working copy as it is: HEAD when nothing is edited."""
    from .testing import work_tree
    tree, head = work_tree(), U.out(work, "rev-parse", "HEAD")
    if tree == U.out(work, "rev-parse", "HEAD^{tree}"):
        return head
    return U.out(work, "-c", "user.name=drift show", "-c", "user.email=drift-show@localhost", "commit-tree", tree, "-p", head, "-m", "drift show")


def careful(work, commit):
    """The files of CAREFUL the snapshot changes that main does not have yet."""
    from .testing import CAREFUL, GATE_BASE
    files = U.out(work, "diff", "--name-only", "--no-renames", f"{GATE_BASE}...{commit}").splitlines()
    return [f for f in files if f.startswith(CAREFUL)]


def steps_to(desk, frm, to):
    changes = U.name_status(U.out(desk, "diff", "--name-status", "-M", frm, to))
    parts = U.parts_at(desk, to)
    programs, login = U.programs_at(desk, to) if any(p.startswith("bin/") for _, p in changes) else ({}, {})
    steps = U.derive(changes, parts, U.loads_at(desk, to), programs, login, U.kept_at(desk, to, parts), U.session_here())
    return [s for s in steps if s["id"] not in LEFT_OUT], [s["id"] for s in steps if s["id"] in ("deps", "session")], parts


def move(desk, to, *git_args, back=False):
    """The checkout to `to` and what that needs: the units that did not come up, or None when git refused."""
    frm = U.out(desk, "rev-parse", "HEAD")
    steps, owed, parts = steps_to(desk, frm, to)
    if back:
        steps = [s for s in steps if s["id"] != "migrate"]  # there is none backwards
    code, err, said = U.move_checkout(desk, to, *git_args)
    if code:
        U.emit(False, "pull", "failed", (U.tail(err) or "git refused") + said)
        return None
    code, down = U.run_steps(desk, steps, parts, False)
    if owed:
        print(f"      left for `drift update`: {', '.join(owed)}")
    return down or ([("a step", "failed")] if code else [])


def show(work=REPO, back=False, desk=None):
    desk = desk or linked_checkout()
    if not desk:
        print("FAIL  no Drift is installed here (`drift install`)")
        return 1
    was = shown(desk)
    if back:
        if not was:
            print("ok    the desktop shows no change")
            return 0
        down = move(desk, was["from"], "checkout", "--quiet", was["branch"], back=True)
        if down is None:
            return 1
        SHOWN.unlink(missing_ok=True)
        print(f"{'FAIL' if down else 'ok':4}  the desktop is back at {U.describe(desk)}" + "".join(f"; {u}: {why}" for u, why in down))
        return 1 if down else 0
    if Path(work).resolve() == desk.resolve():
        print("FAIL  this is the desktop's own checkout: change a worktree and run its `bin/drift show`")
        return 1
    branch = was.get("branch") or U.out(desk, "symbolic-ref", "--quiet", "--short", "HEAD")
    frm = was.get("from") or U.out(desk, "rev-parse", "HEAD")
    edited = U.edited_files(desk)
    if edited or not branch:
        print("FAIL  " + (U.edited_text(edited) if edited else f"{desk} is on no branch: `drift git checkout main` there first"))
        return 1
    commit = snapshot(work)
    risky = careful(work, commit)
    if risky:
        print(f"FAIL  {', '.join(risky[:3])}: a mistake there can cost the desktop, so its tests come first: push it, then `drift show`")
        return 1
    U.git(work, "update-ref", REF, commit)
    code, _, err = U.git(desk, "fetch", "--quiet", str(work), f"+{REF}:{REF}", timeout=90)
    if code:
        print(f"FAIL  {U.tail(err)}")
        return 1
    here = U.out(desk, "rev-parse", "HEAD")
    write_atomic(SHOWN, json.dumps({"repo": str(desk), "branch": branch, "from": frm, "at": commit}))
    down = move(desk, commit, "checkout", "--quiet", "--detach", commit)
    if down is None or down:
        write_atomic(SHOWN, json.dumps(was))
        if down:
            print("FAIL  " + "; ".join(f"{u}: {why}" for u, why in down) + ": the desktop goes back")
            move(desk, here, "checkout", "--quiet", *(["--detach", here] if was else [branch]), back=True)
        return 1
    if U.git(work, "merge-base", "--is-ancestor", commit, "origin/main")[0] == 0 and U.git(desk, "merge-base", "--is-ancestor", branch, commit)[0] == 0:
        U.git(desk, "checkout", "--quiet", "-B", branch, commit)
        SHOWN.unlink()
        print(f"ok    it is on main: the desktop's {branch} is there too ({U.describe(desk)})")
    else:
        print("ok    the desktop shows this worktree (`drift show --back` takes it back)")
    return 0


def show_cmd(back=False):
    try:
        with U.update_lock("drift show"):
            return show(back=back)
    except U.Busy as b:
        print(f"FAIL  {U.busy_text(b)}")
        return 1
