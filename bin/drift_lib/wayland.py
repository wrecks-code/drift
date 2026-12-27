"""The desktop `drift try` opens its window on, spoken to directly over its Wayland socket (no library:
the few messages are written here): what it offers, how large its screen is and which keys the
keyboard has (`probe`), and a connection a nested Hyprland can use (`Relay`)."""
import array
import mmap
import os
import select
import socket
import struct
import threading
from pathlib import Path

# The version of a protocol Hyprland's window asks for without looking at what is offered (aquamarine
# 0.16): with less the desktop ends the connection ("invalid version for global xdg_wm_base"). sway
# 1.12 offers 5. What 6 adds is one more window state the desktop may announce, so `Relay` says 6 to
# Hyprland and asks the desktop for what it has.
ASKED = {"xdg_wm_base": 6}
# Without one of these there is no window at all.
NEEDED = ("wl_compositor", "xdg_wm_base", "zwp_linux_dmabuf_v1")
MOST_FDS = 28   # what libwayland takes in one message


def socket_path(env=None):
    """The socket of the running Wayland session, None without one."""
    env = os.environ if env is None else env
    name = env.get("WAYLAND_DISPLAY") or ""
    if not name:
        return None
    return Path(name) if name.startswith("/") else Path(env.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}") / name


def connect(path):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        s.connect(str(path))
    except OSError:
        s.close()
        raise
    return s


def message(obj, opcode, *args):
    """One request: numbers as 32 bits, a string with its length, NUL and padding."""
    body = b""
    for a in args:
        if isinstance(a, str):
            raw = a.encode() + b"\0"
            body += struct.pack("=I", len(raw)) + raw + b"\0" * (-len(raw) % 4)
        else:
            body += struct.pack("=I", a)
    return struct.pack("=II", obj, (8 + len(body)) << 16 | opcode) + body


def announced(body):
    """(number, interface, version, where the version is) of a wl_registry.global or bind body."""
    number, size = struct.unpack_from("=II", body)
    at = 8 + (size + 3 & ~3)
    return number, bytes(body[8:8 + size - 1]).decode(errors="replace"), struct.unpack_from("=I", body, at)[0], at


def receive(sock, size=65536):
    """(bytes, descriptors) of one read."""
    data, extra, _, _ = sock.recvmsg(size, socket.CMSG_SPACE(4 * 4 * MOST_FDS))
    fds = array.array("i")
    for level, kind, raw in extra:
        if level == socket.SOL_SOCKET and kind == socket.SCM_RIGHTS:
            fds.frombytes(raw[:len(raw) - len(raw) % fds.itemsize])
    return data, list(fds)


class Probe:
    """`globals`: {interface: version}; `screens`: [(width, height)] in the desktop's own points, the
    widest first; `keymap`: the keyboard's keys as XKB text, "" without a keyboard."""

    def __init__(self, sock):
        self.sock, self.next, self.buf, self.fds = sock, 2, bytearray(), []
        self.globals, self.numbers, self.screens, self.keymap = {}, [], [], ""
        registry = self.new(1, 1)
        self.on = {registry: self.found}
        self.round()
        outputs, seat = [], None
        for number, name, version in self.numbers:
            if name == "wl_output":
                screen = {"scale": 1, "turned": False, "mode": None}
                outputs.append(screen)
                self.on[self.bind(registry, number, name, min(version, 2))] = lambda op, body, s=screen: self.screen(s, op, body)
            elif name == "wl_seat" and seat is None:
                seat = self.bind(registry, number, name, 1)
                self.on[seat] = self.seat
        self.keyboard = False
        self.round()
        if self.keyboard:
            self.on[self.new(seat, 1)] = self.keys
            self.round()
        for s in outputs:
            if s["mode"]:
                size = [n // max(1, s["scale"]) for n in s["mode"]]
                self.screens.append(tuple(reversed(size)) if s["turned"] else tuple(size))
        self.screens.sort(reverse=True)

    def new(self, obj, opcode):
        """A request whose one argument is the object it makes."""
        made, self.next = self.next, self.next + 1
        self.sock.sendall(message(obj, opcode, made))
        return made

    def bind(self, registry, number, name, version):
        made, self.next = self.next, self.next + 1
        self.sock.sendall(message(registry, 0, number, name, version, made))
        return made

    def round(self):
        """Every event up to the answer to a wl_display.sync sent now."""
        done = []
        self.on[self.new(1, 0)] = lambda op, body: done.append(True)
        while not done:
            data, fds = receive(self.sock)
            if not data:
                raise ConnectionError("the desktop closed the connection")
            self.buf += data
            self.fds += fds
            while len(self.buf) >= 8:
                obj, word = struct.unpack_from("=II", self.buf)
                size = word >> 16
                if size < 8 or len(self.buf) < size:
                    break
                body = bytes(self.buf[8:size])
                del self.buf[:size]
                if obj in self.on:
                    self.on[obj](word & 0xffff, body)

    def found(self, op, body):
        if op == 0:
            number, name, version, _ = announced(body)
            self.globals[name] = max(version, self.globals.get(name, 0))
            self.numbers.append((number, name, version))

    @staticmethod
    def screen(s, op, body):
        if op == 0:    # geometry: its last number is the transform, odd when the screen stands on its side
            s["turned"] = bool(struct.unpack_from("=i", body, len(body) - 4)[0] % 2)
        elif op == 1:  # mode: 1 is the current one
            flags, width, height, _ = struct.unpack("=Iiii", body)
            if flags & 1:
                s["mode"] = (width, height)
        elif op == 3:
            s["scale"] = struct.unpack("=i", body)[0]

    def seat(self, op, body):
        if op == 0:
            self.keyboard = bool(struct.unpack("=I", body)[0] & 2)

    def keys(self, op, body):
        if op == 0 and self.fds:
            kind, size = struct.unpack("=II", body)
            fd = self.fds.pop(0)
            if kind == 1 and size:
                with mmap.mmap(fd, size, mmap.MAP_PRIVATE, mmap.PROT_READ) as m:
                    self.keymap = m[:].split(b"\0", 1)[0].decode(errors="replace")
            os.close(fd)


def probe(path, timeout=5):
    """What the desktop behind this socket offers (Probe)."""
    with connect(path) as s:
        s.settimeout(timeout)
        p = Probe(s)
        for fd in p.fds:
            os.close(fd)
        return p


class End:
    """One side of a relay: its socket, what came in and what still has to go out."""

    def __init__(self, sock):
        sock.setblocking(False)
        self.sock, self.buf, self.fds, self.out = sock, bytearray(), [], []


class Relay:
    """Passes a connection on message by message, descriptors included, and changes only the versions
    in ASKED. `client`: the end for Hyprland. Runs in a thread of its own until one side closes."""

    def __init__(self, host):
        self.client, mine = socket.socketpair(socket.AF_UNIX, socket.SOCK_STREAM)
        self.host, self.window = End(host), End(mine)
        self.registries, self.real = set(), {}

    def start(self):
        threading.Thread(target=self.run, daemon=True).start()
        return self

    def change(self, sender, obj, op, m):
        if sender is self.window and (obj, op) == (1, 1):
            self.registries.add(struct.unpack_from("=I", m, 8)[0])
        elif obj in self.registries and op == 0:
            number, name, version, at = announced(m[8:])
            if sender is self.host and version < ASKED.get(name, 0):
                self.real[number] = version
                struct.pack_into("=I", m, 8 + at, ASKED[name])
            elif sender is self.window and number in self.real:
                struct.pack_into("=I", m, 8 + at, min(version, self.real[number]))

    def read(self, sender, to):
        """Whole messages go on, with every descriptor that came so far; the rest waits. False: closed."""
        try:
            data, fds = receive(sender.sock)
        except BlockingIOError:
            return True
        except OSError:
            return False
        sender.fds += fds
        if not data:
            return False
        sender.buf += data
        at = 0
        while len(sender.buf) - at >= 8:
            obj, word = struct.unpack_from("=II", sender.buf, at)
            size = word >> 16
            if size < 8:
                return False
            if len(sender.buf) - at < size:
                break
            m = sender.buf[at:at + size]
            self.change(sender, obj, word & 0xffff, m)
            sender.buf[at:at + size] = m
            at += size
        if at:
            to.out.append([bytes(sender.buf[:at]), sender.fds])
            sender.fds = []
            del sender.buf[:at]
        return True

    @staticmethod
    def write(end):
        while end.out:
            data, fds = end.out[0]
            now, later = fds[:MOST_FDS], fds[MOST_FDS:]
            try:
                # More descriptors than one message may carry: the first go with a few bytes only.
                sent = end.sock.sendmsg([data[:4] if later else data],
                                        [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", now))] if now else [])
            except BlockingIOError:
                return True
            except OSError:
                return False
            for fd in now:
                os.close(fd)
            if sent == len(data):
                end.out.pop(0)
            else:
                end.out[0] = [data[sent:], later]
        return True

    def run(self):
        ends = (self.host, self.window)
        going = True
        while going:
            ready, _, _ = select.select([e.sock for e in ends], [e.sock for e in ends if e.out], [])
            for sender, to in (ends, ends[::-1]):
                if sender.sock in ready:
                    going = self.read(sender, to) and going
            for e in ends:
                going = self.write(e) and going
        for e in ends:
            e.sock.close()
            for fd in e.fds + [fd for _, fds in e.out for fd in fds]:
                os.close(fd)
