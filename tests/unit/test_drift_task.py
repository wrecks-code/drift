"""parts/runningTasks/drift-task: the states, a hook's JSON, the command it wraps, a program that dies.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

TOOL = Path(__file__).parents[2] / "parts/runningTasks/drift-task"


class DriftTask(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.file = Path(tmp.name) / "drift/task/tasks.json"
        self.env = {"PATH": os.environ["PATH"], "XDG_RUNTIME_DIR": tmp.name}

    def call(self, *args, **kw):
        kw.setdefault("stdin", None if "input" in kw else subprocess.DEVNULL)
        if kw["stdin"] is None:
            del kw["stdin"]
        return subprocess.run([TOOL, *args], env=self.env, capture_output=True, text=True, timeout=20, **kw)

    def tasks(self):
        return json.loads(self.file.read_text())["tasks"] if self.file.exists() else []

    def states(self):
        return {t["id"]: t["state"] for t in self.tasks()}

    def until(self, holds, what):
        end = time.time() + 15
        while time.time() < end:
            if holds():
                return
            time.sleep(0.02)
        self.fail(what)

    def test_states(self):
        self.call("start", "a", "--title", "Nightly\nbuild")
        [t] = self.tasks()
        self.assertEqual((t["title"], t["state"], t["pid"]), ("Nightly build", "running", os.getpid()))
        self.assertIn(os.getppid(), t["chain"])
        self.call("waiting", "a")
        self.assertEqual(self.states(), {"a": "waiting"})
        self.call("resume", "a")
        [again] = self.tasks()
        self.assertEqual((again["state"], again["since"], again["changed"]), ("running", t["since"], t["changed"]))
        self.call("done", "a")
        self.call("resume", "a")
        self.assertEqual(self.states(), {"a": "done"}, "a late resume does not start a finished task")
        self.call("start", "a")
        self.assertEqual((self.states(), self.tasks()[0]["title"]), ({"a": "running"}, "Nightly build"))
        self.call("done", "a", "--failed")
        self.call("start", "b")
        self.call("clear", "--finished")
        self.assertEqual(self.states(), {"b": "running"})
        self.call("clear", "b")
        self.assertEqual(self.states(), {})

    def test_the_same_state_writes_nothing(self):
        self.call("start", "a")
        before = self.file.stat()
        self.call("start", "a")
        self.assertEqual(before.st_ino, self.file.stat().st_ino)

    def test_only_the_user_reads_it(self):
        self.call("start", "a")
        self.assertEqual(self.file.stat().st_mode & 0o777, 0o600)

    def test_a_hooks_json(self):
        for state in ("start", "waiting", "resume", "done"):
            r = self.call(state, "--stdin", input=json.dumps({"session_id": "s1", "cwd": "/srv/demo-shop", "hook_event_name": "Any"}))
            self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "", ""))
        self.assertEqual([(t["title"], t["state"]) for t in self.tasks()], [("demo-shop", "done")])

    def test_a_hook_never_fails(self):
        for args, text in ((("start",), "no json"), (("start",), "{}"), (("start",), "[]"), (("strat",), "{}"), (("start", "--odd"), "{}")):
            r = self.call(*args, "--stdin", input=text)
            self.assertEqual((r.returncode, r.stdout), (0, ""), args)
        self.file.parent.mkdir(parents=True, exist_ok=True)
        self.file.write_text("broken")
        self.assertEqual(self.call("start", "a").returncode, 0)
        self.assertEqual(self.states(), {"a": "running"})
        self.env["XDG_RUNTIME_DIR"] = "/proc/none"
        self.assertEqual(self.call("start", "a").returncode, 0)

    def test_a_hook_never_hangs(self):
        r, w = os.pipe()
        self.addCleanup(os.close, w)
        self.addCleanup(os.close, r)
        begun = time.time()
        self.assertEqual(self.call("start", "--stdin", stdin=r).returncode, 0)
        self.assertLess(time.time() - begun, 10)

    def test_the_shell_of_a_hook_is_not_the_program(self):
        # `true` after it: the shell stays instead of becoming drift-task.
        subprocess.run(["sh", "-c", f"{TOOL} start a; true"], env=self.env, check=True)
        self.assertEqual(self.tasks()[0]["pid"], os.getpid())

    def test_wrong_words(self):
        self.assertEqual(self.call("strat", "a").returncode, 2)
        self.assertEqual(self.call("run", "a").returncode, 2)
        self.assertEqual(self.call("--help").returncode, 0)

    def test_calls_at_once(self):
        calls = [subprocess.Popen([TOOL, "start", f"t{i}", "--pid", str(os.getpid())], env=self.env) for i in range(12)]
        for c in calls:
            c.wait(20)
        self.assertEqual(len(self.tasks()), 12)

    def test_run_keeps_the_exit_code(self):
        r = self.call("run", "Demo job", "--", "sh", "-c", "echo out; cat; exit 3", input="in")
        self.assertEqual((r.returncode, r.stdout), (3, "out\nin"))
        self.assertEqual([(t["title"], t["state"]) for t in self.tasks()], [("Demo job", "failed")])
        self.assertEqual(self.call("run", "--", "true").returncode, 0)
        self.assertEqual([(t["title"], t["state"]) for t in self.tasks()][1], ("true", "done"))
        self.assertEqual(self.call("run", "--", "no-such-program").returncode, 127)

    def test_run_without_a_runtime_folder(self):
        self.env["XDG_RUNTIME_DIR"] = "/proc/none"
        self.assertEqual(self.call("run", "--", "sh", "-c", "exit 4").returncode, 4)

    def start_job(self, *command):
        job = subprocess.Popen([TOOL, "run", "Demo", "--", *command], env=self.env, start_new_session=True,
                               # A test run in the background of a script has it ignored.
                               preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))
        self.addCleanup(lambda: job.poll() is None and os.killpg(job.pid, signal.SIGKILL))
        self.until(lambda: "running" in self.states().values(), "the job never showed")
        return job

    def test_ctrl_c_ends_the_command_and_forgets_it(self):
        job = self.start_job("sleep", "60")
        os.killpg(job.pid, signal.SIGINT)
        self.assertEqual(job.wait(15), 130)
        self.assertEqual(self.states(), {})

    def test_sigterm_reaches_the_command(self):
        job = self.start_job("sleep", "60")
        job.terminate()
        self.assertEqual(job.wait(15), 143)
        self.assertEqual(list(self.states().values()), ["failed"])

    def test_watch_forgets_a_program_that_died(self):
        watch = subprocess.Popen([TOOL, "watch"], env=self.env)
        self.addCleanup(watch.wait)
        self.addCleanup(watch.kill)
        job = self.start_job("sleep", "60")
        self.call("start", "mine")
        self.call("done", "mine")
        self.call("start", "other")
        os.killpg(job.pid, signal.SIGKILL)
        job.wait()
        self.until(lambda: self.states() == {"mine": "done", "other": "running"}, "the dead job stayed")


if __name__ == "__main__":
    unittest.main()
