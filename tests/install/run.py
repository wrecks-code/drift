#!/usr/bin/python3
"""Installs Drift in a clean Arch and a clean Ubuntu container the way README.md → Installation says,
and ends with 0 only when `drift doctor` has no FAIL there and the rest held (docs/TESTING.md →
The install proof).

  tests/install/run.py [arch|ubuntu|all] [--tree <folder or git url>] [--full] [--fresh] [--keep]

  --tree   what is installed: a folder (a git checkout: its committed HEAD; else its files) or a git
           URL the container can clone. Default: the committed HEAD of this checkout.
  --full   the long parts too: on Ubuntu the builds from source (Hyprland, Quickshell, …), on both the
           whole `drift test`
  --fresh  build the images anew: today's distribution and packages, and every program from source
  --keep   leave the containers running and say how to get in

The commands come out of the README's own blocks, so a README that is wrong fails here. Each runs in
a login shell of a user with sudo, under the container's own systemd; questions are answered as
Enter would. Needs Docker 28 or newer (`writable-cgroups`), no privileged container.

What a long build of --full installed is kept (KEPT) and put back in the next run, until its recipe in
deps.json or a package it was built with changes. So a run that failed late starts again where it failed.
A --full run without a FAIL is noted for `drift release`, which asks for one (drift_lib/release.py)."""
import argparse
import codecs
import hashlib
import json
import os
import pty
import re
import select
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import release  # noqa: E402
from drift_lib.deps import pinned  # noqa: E402

LOGS = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "drift-install-proof"
KEPT = LOGS / "built"
DISTROS = ("arch", "ubuntu")
IMAGE = "drift-install-proof"
SRC = "/srv/drift.git"
CLONE = "~/Projects/drift"
MEMORY = "12g"
CPUS = 6
ANSI = re.compile(r"\x1b(\[[0-9;?!]*[a-zA-Z]|\][^\x1b\x07]*(\x07|\x1b\\))")

# Built from source or fetched for long, on Ubuntu: only with --full. id: (the program its units
# and doctor name, why it is long).
SLOW = {
    "hyprland": ("Hyprland", "Hyprland and nine libraries from source"),
    "hypridle": ("hypridle", "needs the libraries of the Hyprland build"),
    "quickshell": ("qs", "Quickshell from source"),
    "awww": ("awww-daemon", "a Rust build"),
    "mission-center": ("missioncenter", "a Flatpak with its GNOME runtime"),
}

# Where those builds install to, and whose recipe one needs besides its own.
BUILT_INTO = "/usr/local /opt /var/lib/flatpak"
BUILT_ON = {"hypridle": ["hyprland"]}

# What doctor says in a container because it is one. (its text, why)
CONTAINER = [
    (r"hyprctl not reachable", "no Hyprland session runs in the container (no GPU, no seat)"),
    (r"no SSH agent: SSH_AUTH_SOCK is not set", "Drift sets it inside a Hyprland session"),
    (r"Bluetooth: bluetooth\.service is", "the adapter it sees is the host's, through /sys"),
    (r"fs\.inotify\.max_user_instances is", "a setting of the host's kernel, read-only here"),
]

# What `drift uninstall --purge` leaves in the home. (path, why)
LEFT = [
    (r"Projects(/drift)?$", "the checkout, which uninstall names"),
    (r"\.local/share/drift-backups", "the backups, which uninstall names"),
    (r"\.local/share/(fonts|icons|themes)(/|$)", "by-hand programs (`drift deps --build`) are packages, which uninstall names"),
    (r"\.(cargo|rustup)(/|$)|\.local/share/flatpak|\.var(/|$)", "what the builds' own tools keep"),
    (r"\.cache(/|$)", "caches of other programs"),
    (r"\.config/(dconf|pulse)(/|$)|\.config/systemd(/user)?$|\.local/share/(keyrings|flatpak|applications)(/|$)|\.local/state/wireplumber|\.pki(/|$)", "written by other programs"),
    (r"\.(bash_history|bash_profile|profile|sudo_as_admin_successful)$", "the shell's own"),
    (r"\.(config|local)$|\.local/(bin|share|state)$", "the base folders themselves"),
]

NO_NETWORK = re.compile(r"(Failed to connect to|Could not resolve host) \S+|unable to access \S+ The requested URL returned error: 5\d\d")
# A home that is not empty: files of the user's where Drift writes. {path: text}, a "-> " is a link.
OWN = {
    ".config/cliphist/config": "max-items 99999\n",
    ".config/gtk-3.0/gtk.css": "/* mine */\n",
    "dotfiles/gtk4.css": "/* mine, in a dotfiles folder */\n",
    ".config/gtk-4.0/gtk.css": "-> ../../dotfiles/gtk4.css",
    ".config/qt6ct/qt6ct.conf": "[Appearance]\nstyle=Fusion\nicon_theme=breeze\n\n[Fonts]\ngeneral=\"Serif,12\"\n",
    ".config/ghostty/config": "font-size = 15\n",
    ".config/hypr/hyprtoolkit.conf": "accent = rgb(ff0000)\n",
    ".config/hypr/hyprland.lua": "-- mine\nhl.config({ general = { gaps_in = 3 } })\nhl.bind(\"SUPER + Q\", hl.dsp.exec_cmd(\"foot\"))\n",
    ".config/xdg-desktop-portal/portals.conf": "[preferred]\ndefault=gtk\n",
}

MANIFEST = r'''
import hashlib, json, os
home, out = os.path.expanduser("~"), {}
for d, dirs, files in os.walk(home):
    dirs[:] = [x for x in dirs if os.path.relpath(os.path.join(d, x), home) not in ("Projects/drift", ".cache", ".cargo")]
    for n in files + dirs:
        p = os.path.join(d, n)
        out[os.path.relpath(p, home)] = ("-> " + os.readlink(p) if os.path.islink(p) else "dir" if os.path.isdir(p)
            else hashlib.sha256(open(p, "rb").read()).hexdigest() if os.path.isfile(p) else "special")
print("MANIFEST" + json.dumps(out))
'''


def install_blocks(readme):
    """[(distro or "both", [command, …])] of README → Installation, in order. The line above a block
    says whose it is ("On Arch:", "On Ubuntu 26.04:", anything else: both)."""
    m = re.search(r"^## Installation\n(.*?)(?=^## |\Z)", readme, re.M | re.S)
    out = []
    for before, body in re.findall(r"([^\n]*)\n+```sh\n(.*?)```", m.group(1) if m else "", re.S):
        whose = [d for d in DISTROS if d in before.lower()]
        lines = [re.sub(r"\s+#\s.*$", "", l).strip() for l in body.replace("\\\n", " ").splitlines()]
        out.append((whose[0] if len(whose) == 1 else "both", [l for l in lines if l and not l.startswith("#")]))
    return out


def commands_for(readme, distro):
    return [c for whose, lines in install_blocks(readme) if whose in (distro, "both") for c in lines]


def set_aside(problems, rules):
    """(what counts, [(level, text, why)] set aside) of doctor's problems."""
    keep, aside = [], []
    for p in problems:
        why = next((w for rx, w in rules if re.search(rx, p["text"])), None)
        if why:
            aside.append((p["level"], p["text"], why))
        else:
            keep.append(p)
    return keep, aside


def skipped_rules(skipped):
    """The doctor lines a build left out explains: the program missing or old, a unit that runs it."""
    return [(rf"^{re.escape(i)} (not installed|\d\S* is older)|: {re.escape(SLOW[i][0])} not found where systemd looks",
             f"{i} is not built without --full") for i in skipped]


def leftovers(before, after):
    """(unexplained, {why: [path, …]}) of what differs in the home between two manifests."""
    bad, known = [], {}
    for path in sorted(set(before) | set(after)):
        if before.get(path) == after.get(path):
            continue
        ours = "/Projects/drift/" in after.get(path, "")  # a link into the checkout: never a leftover to accept
        why = None if ours else next((w for rx, w in LEFT if path not in before and re.match(rx, path)), None)
        if why:
            known.setdefault(why, []).append(path)
        else:
            bad.append(path + (" (gone)" if path not in after else " (changed)" if path in before else ""))
    return bad, known


def apt_steps(source):
    return [s for s in source["steps"] if s.startswith("sudo apt-get install ")]


def built_key(sources, dep, installed, week):
    """What a kept build is good for: the recipe with its pins, the versions of the packages it was
    built with (`installed`), and for one without a pin (a Flatpak, always the newest) the week."""
    recipes = [pinned(sources[d], s) for d in (dep, *BUILT_ON.get(dep, [])) for s in sources[d]["steps"]]
    unpinned = not (sources[dep].get("version") or sources[dep].get("commit"))
    return hashlib.sha256("\n".join([*recipes, installed, week if unpinned else ""]).encode()).hexdigest()[:16]


def packages(tree, distro, full):
    """What the image downloads beforehand: the README's packages, deps.json's, and the build packages
    of the recipes that run."""
    data = json.loads((tree / "deps.json").read_text())
    out = {e[distro] for e in data["deps"] if e.get(distro) and not (distro == "arch" and e.get("aur")) and not e.get("optional")}
    texts = commands_for((tree / "README.md").read_text(), distro)
    if distro == "ubuntu":
        for e in data["deps"]:
            if e.get("source") and not e.get("optional") and (full or e["id"] not in SLOW):
                texts += data["sources"][e["source"]]["steps"]
    for t in texts:
        m = re.match(r"sudo (?:pacman -S\w*|apt-get install)((?: +[\w.+:-]+)+)$", t)
        out |= {w for w in m.group(1).split() if not w.startswith("-")} if m else set()
    if distro == "arch":
        out.add("cage")  # the greeter step
    return " ".join(sorted(out))


class Run:
    def __init__(self, distro, args, tree, cpus):
        self.distro, self.args, self.tree, self.cpus = distro, args, tree, cpus
        self.name = f"{IMAGE}-{distro}-{os.getpid()}"
        self.fails, self.notes, self.aside, self.times = [], [], [], []
        self.log = open(LOGS / f"{distro}.log", "w")

    def say(self, text):
        print(f"{self.distro:6}  {text}", flush=True)
        self.log.write(f"=== {text}\n")
        self.log.flush()

    def docker(self, *argv, timeout=3600):
        r = subprocess.run(["docker", *argv], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", timeout=timeout)
        self.log.write(f"$ docker {' '.join(argv)[:300]}\n{r.stdout}\n")
        return r.returncode, r.stdout

    def sh(self, command, answer="", timeout=1200):
        """One command in a login shell of the user with a terminal; every question gets `answer`
        and Enter. (exit code, output)"""
        argv = ["docker", "exec", "-it", "-e", "TERM=dumb", "-e", "SYSTEMD_COLORS=0", self.name, "systemd-run", "-q", "--pty", "--wait",
                # Python counts the machine's cores, not the container's.
                "-E", f"PYTHON_CPU_COUNT={len(self.cpus.split(','))}",
                "-p", "PAMName=login", "-p", "User=guest", "-p", "WorkingDirectory=/home/guest", "/bin/bash", "-lc", command]
        self.log.write(f"\n$ {command}\n")
        pid, fd = pty.fork()
        if pid == 0:
            os.execvp("docker", argv)
        out, end, asked = "", time.monotonic() + timeout, 0
        decode = codecs.getincrementaldecoder("utf-8")("replace")
        while True:
            if time.monotonic() > end:
                os.kill(pid, 15)
                out += f"\n(stopped after {timeout} s)\n"
                break
            if not select.select([fd], [], [], 1)[0]:
                continue
            try:
                chunk = os.read(fd, 65536)
            except OSError:
                break
            if not chunk:
                break
            text = decode.decode(chunk)
            out += text
            self.log.write(text.replace("\r", ""))
            self.log.flush()
            # "[Y/n]" (pacman, Drift), in the user's language "[O/n]"; pacman's "(default=1):".
            if re.search(r"(\[\w/\w\]|\(\D*\d[^)]*\) ?:)\s*$", ANSI.sub("", out[asked:])[-200:]):
                asked = len(out)
                os.write(fd, answer.encode() + b"\n")
        code = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
        os.close(fd)
        return code, ANSI.sub("", out).replace("\r", "")

    def step(self, what, command, ok=(0,), **kw):
        """A command that must end with one of `ok`; says what it did and how long it took."""
        start = time.monotonic()
        code, out = self.sh(command, **kw)
        if code not in ok and NO_NETWORK.search(out):
            self.notes.append(f"{what}: run twice, a server was not to be reached: " + NO_NETWORK.search(out).group(0))
            code, out = self.sh(command, **kw)
        took = time.monotonic() - start
        self.times.append((what, took))
        good = code in ok
        self.say(f"{'ok  ' if good else 'FAIL'}  {what} ({took:.0f} s)")
        if not good:
            self.fails.append(f"{what}: `{command}` ended with {code}: " + " | ".join(out.strip().splitlines()[-4:])[-600:])
        return out

    def check(self, what, good, info=""):
        self.say(f"{'ok  ' if good else 'FAIL'}  {what}")
        if not good:
            self.fails.append(what + (f": {info}" if info else ""))

    def manifest(self):
        code, out = self.docker("exec", "-u", "guest", self.name, "python3", "-c", MANIFEST)
        return json.loads(out.split("MANIFEST", 1)[1])

    def start(self):
        start = time.monotonic()
        limits = ["--cpuset-cpus", self.cpus, "--cpu-shares", "256", "--memory", MEMORY, "--memory-swap", MEMORY]
        code, out = self.docker("build", "-f", str(HERE / f"{self.distro}.Dockerfile"), "-t", f"{IMAGE}:{self.distro}", *limits,
                                *(["--no-cache", "--pull"] if self.args.fresh else []),
                                "--build-arg", "PACKAGES=" + packages(self.tree, self.distro, self.args.full), str(HERE))
        if code:
            raise RuntimeError(f"the image was not built: {out[-600:]}")
        self.say(f"ok    a clean system ({time.monotonic() - start:.0f} s)")
        # systemd as pid 1 without --privileged: its own writable cgroups are all it needs.
        # SYS_NICE: Arch's sway has that file capability and does not start without it.
        code, out = self.docker("run", "-d", "--rm", "--name", self.name, "--hostname", self.distro, "--security-opt", "writable-cgroups=true",
                                "--cgroupns=private", "--cap-add", "SYS_NICE", "--tmpfs", "/run", "--tmpfs", "/tmp:exec,mode=1777", *limits, "--cpus", str(len(self.cpus.split(","))), f"{IMAGE}:{self.distro}")
        if code:
            raise RuntimeError(f"the container did not start: {out[-600:]}")
        for _ in range(60):
            code, out = self.docker("exec", "-u", "guest", "-e", "XDG_RUNTIME_DIR=/run/user/1000", self.name, "systemctl", "--user", "is-system-running")
            if out.strip() in ("running", "degraded"):
                return
            time.sleep(0.5)
        raise RuntimeError(f"no systemd user session in the container: {out[-300:]}")

    def install(self, url):
        """The README's block, line by line."""
        readme = (self.tree / "README.md").read_text()
        commands = commands_for(readme, self.distro)
        if not any("git clone" in c for c in commands) or not any("drift setup" in c for c in commands):
            raise RuntimeError("README.md → Installation has no block with `git clone` and `drift setup`")
        self.before = None
        for c in commands:
            if "git clone" in c:
                self.before = self.manifest()
                if "git@" in c or "ssh://" in c:
                    self.notes.append("the README clones over SSH, which needs a GitHub key: a stranger needs the https address")
                c = re.sub(r"(git@|https://|ssh://)\S+", url, c)
            built = re.search(r"drift deps --build (\S+)", c)
            if built:
                self.build(built.group(1))
                continue
            # `drift deps` ends with 1 while something is left to build: the next step.
            self.step(c, c, ok=(0, 1) if re.search(r"drift deps$", c) else (0,))
        # docs/INSTALL.md → `drift install`: ~/.local/bin on PATH (Ubuntu's ~/.profile does it at login).
        self.step("~/.local/bin on PATH", 'command -v drift || echo \'export PATH="$HOME/.local/bin:$PATH"\' >> ~/.bash_profile')
        self.before[".bash_profile"] = self.manifest().get(".bash_profile")
        self.step("logged in again, `drift` is found", "command -v drift")
        # bin/drift-session takes the mark away at the first login; no session runs here, so this does.
        mark = "~/.local/state/drift/welcome"
        self.check("the first install marks the welcome page", self.sh(f"test -e {mark}")[0] == 0)
        self.step("a second install after it was shown", f"rm -f {mark} && drift install")
        self.check("and does not mark it again", self.sh(f"test ! -e {mark}")[0] == 0)

    def missing(self):
        """The ids `drift deps` still wants built by hand, in the order that works."""
        code, out = self.sh("drift deps --json")
        data = json.loads(out[out.index('{"system"'):].strip().splitlines()[0])
        left = [d["id"] for d in data["deps"] if d["neededHere"] and not d["installed"]]
        packaged = [d["id"] for d in data["deps"] if d["id"] in left and not d["byHand"]]
        self.check("every packaged program is there after `drift setup`", not packaged, ", ".join(packaged))
        code, out = self.sh("drift deps")
        left = [i for i in left if i not in packaged] + re.findall(r"too old on .*?: (\S+) ", out)
        return sorted(left, key=lambda i: (list(SLOW).index(i) if i in SLOW else -1))

    def build(self, dep):
        if dep in SLOW and self.distro == "ubuntu" and not self.args.full:
            if dep not in self.skipped:
                self.skipped.append(dep)
            return
        if dep in SLOW and self.distro == "ubuntu":
            return self.build_or_kept(dep)
        self.step(f"drift deps --build {dep}", f"drift deps --build {dep}", answer="y", timeout=5400)

    def build_or_kept(self, dep):
        """A long build, or what it installed the last time when nothing it is made from changed."""
        data = json.loads((self.tree / "deps.json").read_text())
        source = next(d["source"] for d in data["deps"] if d["id"] == dep)
        apt = apt_steps(data["sources"][source])
        for s in apt:
            self.step(f"{dep}: the packages it is built with", s)
        names = " ".join(w for s in apt for w in s.split()[3:] if not w.startswith("-"))
        installed = self.sh(f"dpkg-query -W {names}")[1] if names else ""
        key = built_key(data["sources"], source, installed, time.strftime("%G-%V"))
        kept = KEPT / f"{dep}-{key}.tar"
        if kept.exists() and not self.args.fresh:
            start = time.monotonic()
            with open(kept, "rb") as f:
                r = subprocess.run(["docker", "exec", "-i", self.name, "tar", "-x", "--xattrs", "-C", "/"], stdin=f, capture_output=True)
            if r.returncode == 0:
                self.docker("exec", self.name, "ldconfig")
                took = time.monotonic() - start
                self.times.append((dep, took))
                self.say(f"ok    {dep}: as built on {time.strftime('%Y-%m-%d', time.localtime(kept.stat().st_mtime))}, nothing it is made from changed ({took:.0f} s)")
                return
            self.log.write(r.stderr.decode(errors="replace"))
        self.docker("exec", self.name, "touch", "/run/build-begins")
        failed = len(self.fails)
        self.step(f"drift deps --build {dep}", f"drift deps --build {dep}", answer="y", timeout=5400)
        if len(self.fails) == failed:
            self.keep(kept, dep)

    def keep(self, kept, dep):
        """Everything the build put into BUILT_INTO (by the time it was made there, which no installer
        sets back), in place of the older ones of `dep`."""
        KEPT.mkdir(parents=True, exist_ok=True)
        part = kept.with_suffix(".part")
        find = f"find {BUILT_INTO} -cnewer /run/build-begins -print0 2>/dev/null | tar -c --xattrs --no-recursion --null -T -"
        with open(part, "wb") as f:
            r = subprocess.run(["docker", "exec", self.name, "sh", "-c", find], stdout=f, stderr=subprocess.PIPE)
        if r.returncode:
            part.unlink()
            self.notes.append(f"{dep} was not kept for the next run: {r.stderr.decode(errors='replace')[-200:]}")
            return
        for old in KEPT.glob(f"{dep}-*.tar"):
            old.unlink()
        part.rename(kept)

    def doctor(self):
        code, out = self.sh("drift doctor --json")
        start = out.find('{"time"')
        if start < 0:
            self.check("drift doctor answers", False, out[-400:])
            return
        problems = json.loads(out[start:].strip().splitlines()[0])["problems"]
        left, self.aside = set_aside(problems, CONTAINER + skipped_rules(self.skipped))
        fails = [p["text"] for p in left if p["level"] == "FAIL"]
        self.warns = [p["text"] for p in left if p["level"] == "WARN"]
        self.check(f"drift doctor: no FAIL ({len(self.warns)} WARN, {len(self.aside)} set aside)", not fails, " || ".join(fails))

    def runs(self):
        """The result runs, as far as a container shows it."""
        if self.sh("command -v qs")[0] == 0:
            if self.args.full:
                self.step("drift test: every suite", f"cd {CLONE} && drift test --force", timeout=3600)
            else:
                self.step("every surface loads (drift test shells, a headless sway)", "drift test --force shells")
        else:
            self.notes.append("no surface was started: Quickshell is not built without --full")
        if self.sh("command -v start-hyprland")[0] == 0:
            out = self.step("Hyprland accepts the config with Drift in it", "Hyprland --verify-config")
            self.check("no config error", "config ok" in out, out[-400:])

    def hooks(self, local):
        """A stranger's commit and push go through the hooks, which `drift install` switched on: this
        machine has no list of words for `drift deny`, and nothing may fail for that."""
        self.check("no ~/.config/drift/deny-words here", self.sh("test ! -e ~/.config/drift/deny-words")[0] == 0)
        self.step("drift lint", "drift lint")
        git = f"cd {CLONE} && git -c user.name=Guest -c user.email=guest@localhost"
        self.step("a commit through the hooks", f"{git} switch -q -c proof && echo >> docs/INSTALL.md && {git} commit -qam 'A proof'")
        if local:
            self.step("a push through the hooks", f"cd {CLONE} && git push -q origin proof")
        self.step("back on main", f"cd {CLONE} && git switch -q main && git branch -qD proof")

    def versions(self):
        out = self.step("drift version", "drift version")
        self.notes.append("drift version: " + " | ".join(out.strip().splitlines()))
        code, out = self.sh("drift update")
        self.notes.append(f"drift update ended with {code}: " + " | ".join(out.strip().splitlines()[-6:]))

    def uninstall(self):
        self.step("drift uninstall --purge", "drift uninstall --purge")
        bad, known = leftovers(self.before, self.manifest())
        self.check("the home is as before, apart from what uninstall names", not bad, ", ".join(bad[:20]))
        for why, paths in known.items():
            self.log.write(f"left ({why}): {', '.join(paths)}\n")
        code, out = self.sh("systemctl --user list-unit-files 'drift-*' cliphist.service --state=enabled --no-legend")
        self.check("no unit of Drift is left enabled", not out.strip(), out.strip()[:300])

    def own_files(self):
        """A home with files of the user's where Drift writes: installed, coloured twice, uninstalled, and
        every one is as it was, byte for byte, the desktop settings too."""
        lines = []
        for path, text in OWN.items():
            lines.append(f"mkdir -p {shlex.quote(os.path.dirname(path))}")
            lines.append(f"ln -s {shlex.quote(text[3:])} {shlex.quote(path)}" if text.startswith("-> ") else f"printf %s {shlex.quote(text)} > {shlex.quote(path)}")
        keys = "gsettings list-recursively org.gnome.desktop.interface | sort"
        self.sh(" && ".join(lines + ["gsettings set org.gnome.desktop.interface icon-theme Adwaita", "gsettings set org.gnome.desktop.interface cursor-size 40"]))
        before, settings = self.manifest(), self.sh(keys)[1]
        missing = [p for p in OWN if p not in before]
        self.check("own files: written", not missing, ", ".join(missing))
        self.step("own files: installed and set up", f"{CLONE}/bin/drift install && ~/.local/bin/drift setup", answer="y")
        self.step("own files: coloured again after a change", "echo x >> ~/.config/gtk-3.0/gtk.css && ~/.local/bin/drift theme")
        during = self.manifest()
        same = [p for p in OWN if during.get(p) == before[p] and p not in (".config/cliphist/config", ".config/xdg-desktop-portal/portals.conf", "dotfiles/gtk4.css")]
        self.check("own files: Drift was really in them", not same, ", ".join(same))
        self.check("own files: cliphist's and the portals' stay untouched", all(during.get(p) == before[p] for p in (".config/cliphist/config", ".config/xdg-desktop-portal/portals.conf")))
        out = self.step("own files: uninstalled", "~/.local/bin/drift uninstall --purge")
        bad, _ = leftovers(before, self.manifest())
        self.check("own files: every one is as before, byte for byte", not bad, ", ".join(bad) + "\n" + out[-1500:])
        after = self.sh(keys)[1]
        self.check("own files: the desktop settings are as before", after == settings,
                   " | ".join(sorted(set(after.splitlines()) ^ set(settings.splitlines()))[:12]))

    def own_configs(self):
        """Homes that are not empty: a hyprland.conf, a hyprland.lua of the user's own."""
        drift = f"{CLONE}/bin/drift"
        self.sh(f"rm -rf ~/.config/hypr && mkdir -p ~/.config/hypr && echo 'bind = SUPER, Q, exec, foot' > ~/.config/hypr/hyprland.conf && {drift} install")
        self.sh("~/.local/bin/drift setup --yes </dev/null")
        self.check("an own hyprland.conf: --yes writes no hyprland.lua beside it", self.sh("test ! -e ~/.config/hypr/hyprland.lua")[0] == 0)
        code, out = self.sh("~/.local/bin/drift doctor")
        self.check("an own hyprland.conf: doctor says Drift is not loaded", "old config format" in out)
        self.sh("~/.local/bin/drift setup")
        self.check("an own hyprland.conf: Enter alone is a no", self.sh("test ! -e ~/.config/hypr/hyprland.lua")[0] == 0)
        self.sh("~/.local/bin/drift setup", answer="y")
        code, out = self.sh("cat ~/.config/hypr/hyprland.lua ~/.config/hypr/hyprland.conf")
        self.check("an own hyprland.conf: a yes writes hyprland.lua and leaves it", 'require("drift")' in out and "exec, foot" in out, out)
        self.sh("rm ~/.config/hypr/hyprland.conf && echo 'hl.config({ general = { gaps_in = 3 } })' > ~/.config/hypr/hyprland.lua && ~/.local/bin/drift setup --yes </dev/null")
        self.check("an own hyprland.lua: --yes leaves it alone", "drift" not in self.sh("cat ~/.config/hypr/hyprland.lua")[1])
        self.sh("~/.local/bin/drift setup", answer="y")
        code, out = self.sh("cat ~/.config/hypr/hyprland.lua")
        self.check("an own hyprland.lua: a yes adds the one line", out.strip().splitlines() == ['require("drift")', "hl.config({ general = { gaps_in = 3 } })"], out)

    def go(self, url):
        start = time.monotonic()
        self.skipped, self.warns = [], []
        try:
            self.start()
            local = url is None
            if local:
                self.docker("cp", str(self.tree.parent / "drift.git"), f"{self.name}:{SRC}")
                self.docker("exec", self.name, "chown", "-R", "guest:", SRC)
                url = f"file://{SRC}"
            self.install(url)
            for dep in self.missing():
                self.build(dep)
            self.doctor()
            self.runs()
            self.hooks(local)
            self.versions()
            self.uninstall()
            self.own_files()
            self.own_configs()
        except Exception as e:  # noqa: BLE001 - the other distro's run goes on
            self.fails.append(f"{type(e).__name__}: {e}")
            self.say(f"FAIL  {e}")
        finally:
            if self.args.keep:
                self.notes.append(f"kept: docker exec -it {self.name} su - guest; docker rm -f {self.name}")
            else:
                self.docker("rm", "-f", self.name)
        self.took = time.monotonic() - start
        return self

    def summary(self):
        lines = [f"\n{self.distro}: {'FAIL' if self.fails else 'ok'} in {self.took / 60:.1f} min (log: {LOGS / (self.distro + '.log')})"]
        lines += [f"  FAIL  {f}" for f in self.fails]
        lines += [f"  WARN  {w}" for w in self.warns]
        lines += [f"  skipped (--full builds it): {i}: {SLOW[i][1]}" for i in self.skipped]
        lines += [f"  set aside  {level} {text}\n             because {why}" for level, text, why in self.aside]
        lines += [f"  note  {n}" for n in self.notes]
        print("\n".join(lines))
        self.log.write("\n".join(lines) + "\n")
        self.log.close()


def one_commit(tree, work):
    """A folder's committed HEAD (or, without git, its files) as `work`/drift.git with one commit on
    `main` and no tags, what the first strangers clone, and checked out as `work`/tree."""
    def git(*argv, **kw):
        r = subprocess.run(["git", "-c", "user.name=proof", "-c", "user.email=proof@localhost", *argv], capture_output=True, text=True, **kw)
        if r.returncode:
            sys.exit(f"git {' '.join(argv)}: {r.stderr.strip()}")
        return r.stdout.strip()
    bare = work / "drift.git"
    git("init", "-q", "--bare", "-b", "main", str(bare))
    if (tree / ".git").exists():
        git("-C", str(bare), "fetch", "-q", str(tree), "HEAD")
        sha = git("-C", str(bare), "rev-parse", "FETCH_HEAD^{tree}")
    else:
        git("--git-dir", str(bare), "--work-tree", str(tree), "add", "-A", cwd=tree)
        sha = git("--git-dir", str(bare), "write-tree")
        (bare / "index").unlink()
    git("-C", str(bare), "update-ref", "refs/heads/main", git("-C", str(bare), "commit-tree", sha, "-m", "Drift"))
    git("clone", "-q", str(bare), str(work / "tree"))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("distro", nargs="?", default="all", choices=(*DISTROS, "all"))
    p.add_argument("--tree", default=str(REPO))
    p.add_argument("--full", action="store_true")
    p.add_argument("--fresh", action="store_true")
    p.add_argument("--keep", action="store_true")
    a = p.parse_args()
    if not shutil.which("docker") or subprocess.run(["docker", "info"], capture_output=True).returncode:
        sys.exit("no Docker to talk to (`docker info`)")
    distros = DISTROS if a.distro == "all" else (a.distro,)
    # At most half the cores and never more than CPUS, shared out: the desktop keeps the rest.
    cores = sorted(os.sched_getaffinity(0))
    cores = cores[len(cores) // 2:][-CPUS:]
    each = max(1, len(cores) // len(distros))
    LOGS.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="drift-install-") as tmp:
        work, folder = Path(tmp), Path(a.tree).expanduser()
        url = None if folder.is_dir() else a.tree
        if url:
            if subprocess.run(["git", "clone", "-q", "--depth", "1", url, str(work / "tree")]).returncode:
                return 2
        else:
            one_commit(folder.resolve(), work)
        work_files = release.proof_files(work / "tree", "HEAD")
        runs = [Run(d, a, work / "tree", ",".join(map(str, cores[i * each:(i + 1) * each]))) for i, d in enumerate(distros)]
        with ThreadPoolExecutor(len(runs)) as pool:
            done = list(pool.map(lambda r: r.go(url), runs))
    for r in done:
        r.summary()
        if a.full and not r.fails:
            release.note_proof(r.distro, work_files)
    return 1 if any(r.fails for r in done) else 0


if __name__ == "__main__":
    sys.exit(main())
