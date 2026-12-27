"""`drift lint` fails on a Socket that is closed or destroyed inside its own onError or
onConnectedChanged (qs crashed there); later (destroy(100), Qt.callLater) passes.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib.lint import socket_handler_problems  # noqa: E402

MAIN = """Component {
    Socket {
        connected: true
        onConnectedChanged: {
            if (connected) {
                write(line);
                connected = false;
            } else if (!connected) {
                destroy();
            }
        }
        onError: destroy()
    }
}
"""

FIXED = """Socket {
    id: sock
    onConnectedChanged: {
        if (connected)
            Qt.callLater(() => sock.connected = false);
        else
            destroy(100);
    }
    onError: free()
    function free() { destroy(); }
}
Item {
    onVisibleChanged: destroy()
}
"""


class SocketHandlers(unittest.TestCase):
    def test_main_fails(self):
        self.assertEqual(socket_handler_problems(MAIN), [
            (7, "onConnectedChanged", "connected = false"),
            (9, "onConnectedChanged", "destroy()"),
            (12, "onError", "destroy()")])

    def test_later_passes(self):
        self.assertEqual(socket_handler_problems(FIXED), [])

    def test_repo_passes(self):
        root = Path(__file__).parents[2]
        bad = [(str(f.relative_to(root)), p) for d in ("kit", "parts", "surfaces") for f in (root / d).rglob("*.qml")
               if not any(x.is_symlink() for x in [f, *f.parents]) for p in socket_handler_problems(f.read_text())]
        self.assertEqual(bad, [])


if __name__ == "__main__":
    unittest.main()
