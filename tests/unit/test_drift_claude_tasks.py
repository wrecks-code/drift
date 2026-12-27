"""parts/runningTasks/drift-claude-tasks on made-up sessions: which count, which ask something, what of
them is written. No real session is read.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import importlib.machinery
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

TOOL = Path(__file__).parents[2] / "parts/runningTasks/drift-claude-tasks"
sys.dont_write_bytecode = True
_loader = importlib.machinery.SourceFileLoader("drift_claude_tasks", str(TOOL))
T = importlib.util.module_from_spec(importlib.util.spec_from_loader("drift_claude_tasks", _loader))
_loader.exec_module(T)
START = T.core.stat(os.getpid())[1]
MIN = 60000


def said(text):
    return {"type": "assistant", "message": {"content": [{"type": "text", "text": text}]}}


def used(name, given=None, tid="t1"):
    return {"type": "assistant", "message": {"content": [{"type": "tool_use", "id": tid, "name": name, "input": given or {}}]}}


def result(tid="t1"):
    return {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": tid}]}}


def prompt(text="Go on"):
    return {"type": "user", "message": {"content": text}}


class Asks(unittest.TestCase):
    def test_a_question(self):
        for records in ([said("Done. Shall I go on?")], [said("**Which one?**\n")], [said("Which one (`a` or `b`?)")],
                        [said("Which one?"), {"type": "system"}, {"type": "api-request"}],
                        [used("AskUserQuestion")], [said("Look:"), used("AskUserQuestion")],
                        [said("Done."), used("mcp__demo__wrap_up", {"ask": "Which one"}), result()]):
            self.assertTrue(T.asks(records), records)

    def test_no_question(self):
        for records in ([], [said("Done.")], [said("Why? Because.")], [said("Which one?"), prompt()],
                        [used("AskUserQuestion"), result()], [used("AskUserQuestion"), prompt()],
                        [used("wrap_up", {"ask": ""}), result()], [used("wrap_up", {"ask": "x"}), result(), prompt(), said("Done.")],
                        [said("Which one?"), used("Read"), result()],
                        [{**said("Which one?"), "isSidechain": True}]):
            self.assertFalse(T.asks(records), records)

    def test_records_of_another_shape(self):
        for record in ({}, {"type": "assistant"}, {"type": "assistant", "message": "x?"}, {"type": "assistant", "message": {"content": 3}},
                       {"type": "assistant", "message": {"content": ["x?", None, {"type": "tool_use", "name": None, "input": "x"}]}}):
            self.assertFalse(T.asks([record]), record)


class Sessions(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        T.CLAUDE = self.home / ".claude"
        (T.CLAUDE / "sessions").mkdir(parents=True)
        (T.CLAUDE / "projects/demo").mkdir(parents=True)

    def put(self, sid, status="busy", ago=0, records=None, **more):
        data = {"sessionId": sid, "name": f"Demo {sid}", "status": status, "statusUpdatedAt": T.core.now() - ago * MIN, "pid": os.getpid(),
                "procStart": str(START), "kind": "interactive", "madeUpToken": "never-copied"}
        (T.CLAUDE / f"sessions/{sid}.json").write_text(json.dumps({**data, **more}))
        if records is not None:
            (T.CLAUDE / f"projects/demo/{sid}.jsonl").write_text("".join(json.dumps(r) + "\n" for r in records))

    def states(self, reader):
        return {t["id"]: t["state"] for t in reader.tasks()}

    def test_the_states(self):
        self.put("a")
        self.put("b", "idle", records=[said("Done.")])
        self.put("c", "idle", records=[said("Which one?")])
        self.put("d", "idle")
        self.put("odd", "something-new", records=[said("Which one?")])
        self.assertEqual(self.states(T.Reader(30)), {"a": "running", "b": "done", "c": "waiting", "d": "done", "odd": "done"})

    def test_what_does_not_count(self):
        self.put("dead", pid=2 ** 22 + 5)
        self.put("reused", procStart="1")
        self.put("other", kind="background")
        self.put("shape", statusUpdatedAt=None)
        (T.CLAUDE / "sessions/broken.json").write_text("{broken")
        (T.CLAUDE / "sessions/list.json").write_text("[]")
        self.assertEqual(self.states(T.Reader(30)), {})

    def test_long_idle_at_the_start(self):
        self.put("old", "idle", 40, records=[said("Which one?")])
        self.put("new", "idle", 10)
        reader = T.Reader(30)
        self.assertEqual(self.states(reader), {"new": "done"})
        self.assertEqual(self.states(reader), {"new": "done"})
        self.put("old", "busy")
        self.assertEqual(self.states(reader)["old"], "running")
        self.put("old", "idle", records=[said("Which one?")])
        self.assertEqual(self.states(reader)["old"], "waiting")

    def test_a_transcript_behind_the_status_is_read_again(self):
        self.put("a", "idle", records=[said("Done.")])
        reader = T.Reader(30)
        self.assertEqual(self.states(reader), {"a": "done"})
        (T.CLAUDE / "projects/demo/a.jsonl").write_text(json.dumps(said("Which one?")))
        self.assertEqual(self.states(reader), {"a": "done"}, "not before its time")
        reader.again["a"] = 0
        self.assertEqual(self.states(reader), {"a": "waiting"})
        self.assertEqual(reader.again, {})

    def test_only_the_end_of_a_huge_transcript(self):
        self.put("a", "idle")
        path = T.CLAUDE / "projects/demo/a.jsonl"
        with open(path, "wb") as fh:
            fh.truncate(150 * 1024 * 1024)
            fh.seek(0, os.SEEK_END)
            fh.write(b"\n" + json.dumps(said("Which one?")).encode() + b"\n")
        begun = time.monotonic()
        self.assertEqual(self.states(T.Reader(30)), {"a": "waiting"})
        self.assertLess(time.monotonic() - begun, 2)

    def test_two_profiles(self):
        for arg, name in ((["--user-data-dir=/srv/demo/Claude-Work"], "Work"), (["--user-data-dir=/srv/demo/Claude"], ""), ([], "")):
            p = subprocess.Popen([sys.executable, "-c", "import time; print(flush=True); time.sleep(60)", *arg], stdout=subprocess.PIPE)
            self.addCleanup(p.stdout.close)
            self.addCleanup(p.wait)
            self.addCleanup(p.kill)
            p.stdout.readline()
            self.assertEqual(T.profile([p.pid]), name)

    def test_the_program(self):
        env = {"PATH": os.environ["PATH"], "HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.home / "run")}
        self.put("a")
        self.put("b", "idle", records=[said("Is this private?")])
        r = subprocess.run([TOOL, "count"], env=env, capture_output=True, text=True, timeout=20)
        self.assertEqual(r.stdout, "waiting=1 done=0 running=1\n")
        out = self.home / "run/drift/task/claude.json"
        job = subprocess.Popen(["sleep", "60"])
        self.addCleanup(job.wait)
        self.addCleanup(job.kill)
        self.put("c", pid=job.pid, procStart=str(T.core.stat(job.pid)[1]))
        p = subprocess.Popen([TOOL, "watch", "30"], env=env)
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)

        def until(want):
            got, end = None, time.time() + 15
            while time.time() < end:
                got = {t["id"]: t["state"] for t in json.loads(out.read_text())["tasks"]} if out.exists() else None
                if got == want:
                    return
                time.sleep(0.02)
            self.fail(f"{got} is not {want}")
        until({"a": "running", "b": "waiting", "c": "running"})
        self.assertEqual(out.stat().st_mode & 0o777, 0o600)
        self.assertNotIn("never-copied", out.read_text())
        self.assertNotIn("private", out.read_text())
        job.kill()
        until({"a": "running", "b": "waiting"})
        self.put("b")  # Written in place.
        until({"a": "running", "b": "running"})
        fresh = T.CLAUDE / "sessions/a.new"
        fresh.write_text((T.CLAUDE / "sessions/a.json").read_text().replace("busy", "idle"))
        fresh.replace(T.CLAUDE / "sessions/a.json")
        until({"a": "done", "b": "running"})


if __name__ == "__main__":
    unittest.main()
