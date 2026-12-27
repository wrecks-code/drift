"""`drift doctor`: which SSH agent answers on SSH_AUTH_SOCK, and a WARN when none does."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import common, doctor  # noqa: E402


class SshAgent(unittest.TestCase):
    def check(self, sock, code):
        common.items.clear()
        doctor.check_ssh_agent(sock=sock, ask=lambda cmd, timeout: (code, ""))
        return [(i["level"], i["text"]) for i in common.items]

    def test_the_agent_is_named(self):
        self.assertEqual(self.check("/run/user/1000/gcr/ssh", 1)[0][0], "ok")
        self.assertIn("the keyring's", self.check("/run/user/1000/gcr/ssh", 0)[0][1])
        self.assertIn("OpenSSH's", self.check("/run/user/1000/openssh_agent", 1)[0][1])
        self.assertIn("/tmp/my.sock", self.check("/tmp/my.sock", 0)[0][1])

    def test_none_answers(self):
        level, text = self.check("/run/user/1000/gcr/ssh", 2)[0]
        self.assertEqual(level, "WARN")
        self.assertIn("does not answer", text)
        self.assertEqual(self.check("", 0)[0][0], "WARN")


if __name__ == "__main__":
    unittest.main()
