"""One IPC shape (bin/drift_lib/lint_ipc.py): each surface's SurfaceIpc block, the verbs that
act, and DEVELOPING.md's table in step with them.
Run: python3 -m unittest tests.unit.test_lint_ipc"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import lint_ipc  # noqa: E402


class Ipc(unittest.TestCase):
    def test_blocks_and_their_verbs(self):
        text = """SurfaceShell {
    SurfaceIpc {
        target: "dock"
        function hold(who: string): void {
        }
    }
    IpcHandler {
        target: "test"
        function landingState(): string {
        }
    }
}
"""
        self.assertEqual(lint_ipc.surface_blocks(text), [("SurfaceIpc", "dock", ["hold"]), ("IpcHandler", "test", ["landingState"])])

    def test_the_kit_minimum(self):
        self.assertEqual(lint_ipc.kit_verbs(), ["toggle", "open", "close", "state"])

    def test_every_surface_has_a_row_that_matches(self):
        rows = lint_ipc.ipc_rows()
        self.assertEqual(rows, lint_ipc.table_rows())
        self.assertTrue(all("`state`" in v for v in rows.values()))
        self.assertIn("`prev`", rows["switcher"])


if __name__ == "__main__":
    unittest.main()
