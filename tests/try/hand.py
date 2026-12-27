"""A mouse and a keyboard on a headless sway, for the window of `drift try` in it: virtual devices
(wlr-virtual-pointer, virtual-keyboard) spoken with drift_lib.wayland. What they do reaches the
nested Hyprland the way a real desktop's input does, through the window. German keys, so a test sees
that the window took the desktop's layout and not Hyprland's own US one."""
import os
import socket
import time

from drift_lib import wayland

KEYMAP = """xkb_keymap {
  xkb_keycodes { include "evdev+aliases(qwertz)" };
  xkb_types { include "complete" };
  xkb_compat { include "complete" };
  xkb_symbols { include "pc+de+inet(evdev)" };
};
"""
# The kernel's numbers (linux/input-event-codes.h).
LEFT, RIGHT = 0x110, 0x111
CTRL, ALT, SPACE, ESCAPE, J, SUPER = 29, 56, 57, 1, 36, 125


class Hand:
    def __init__(self, path, width, height):
        self.size = (width, height)
        self.sock = wayland.connect(path)
        self.sock.settimeout(5)
        p = wayland.Probe(self.sock)
        numbers = {name: number for number, name, _ in p.numbers}
        seat = p.bind(2, numbers["wl_seat"], "wl_seat", 1)
        pointers = p.bind(2, numbers["zwlr_virtual_pointer_manager_v1"], "zwlr_virtual_pointer_manager_v1", 1)
        keyboards = p.bind(2, numbers["zwp_virtual_keyboard_manager_v1"], "zwp_virtual_keyboard_manager_v1", 1)
        self.pointer, self.keyboard = p.next, p.next + 1
        p.next += 2
        self.send(pointers, 0, seat, self.pointer)
        self.send(keyboards, 0, seat, self.keyboard)
        raw = KEYMAP.encode() + b"\0"
        fd = os.memfd_create("keymap")
        os.write(fd, raw)
        socket.send_fds(self.sock, [wayland.message(self.keyboard, 0, 1, len(raw))], [fd])
        os.close(fd)
        p.round()

    def send(self, obj, opcode, *args):
        self.sock.sendall(wayland.message(obj, opcode, *args))

    def now(self):
        return int(time.monotonic() * 1000) & 0xffffffff

    def move(self, x, y):
        self.send(self.pointer, 1, self.now(), x, y, *self.size)
        self.send(self.pointer, 4)

    def click(self, x, y, button=LEFT):
        # Two moves: the first may only enter the window.
        self.move(x - 3, y)
        time.sleep(0.1)
        self.move(x, y)
        time.sleep(0.1)
        for down in (1, 0):
            self.send(self.pointer, 2, self.now(), button, down)
            self.send(self.pointer, 4)
            time.sleep(0.05)

    def keys(self, *codes, hold=0.0):
        """Pressed in this order and let go in the other, `hold` seconds later; back `hold` seconds after."""
        for down, order in ((1, codes), (0, codes[::-1])):
            for code in order:
                self.send(self.keyboard, 1, self.now(), code, down)
                time.sleep(0.03)
            time.sleep(hold)
