"""The Lua string quoter (bin/drift_lib/luastring.py) and the two generators that use it (`drift
apply`'s lua(), drift-displays' monitor rules): a string with control characters, quotes,
backslashes and non-ASCII text comes back byte for byte. Against a real `lua` where one is
installed, and always against this test's own reader of Lua string literals.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import importlib.machinery
import importlib.util
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib.apply import lua  # noqa: E402
from drift_lib.luastring import quote, unquote  # noqa: E402

LUA = shutil.which("lua5.4") or shutil.which("lua")

SAMPLES = [
    "",
    "plain",
    "\x01",
    "\x011 a digit after a control character",
    "nul \x00 bell \x07 escape \x1b del \x7f",
    'say "hi"',
    "it's",
    "back\\slash \\n not a newline \\",
    "lines\nand\ttabs\rand ]] [[ brackets",
    "Ümlaut, 日本語, 🖥️ Acme U2700QE",
    "lone \ud800 surrogate",
]


def raw(s):
    """The bytes Lua holds for `s`."""
    return s.encode("utf-8", "surrogatepass")


def read(literal):
    """A Lua 5.4 double-quoted literal (the forms quote() writes, and Lua's other short escapes)
    as bytes: the reader for when no `lua` is installed."""
    assert literal[0] == literal[-1] == '"', literal
    body, out, i = literal[1:-1].encode("utf-8", "surrogatepass"), bytearray(), 0
    simple = {ord(k): v for k, v in {"n": 10, "t": 9, "r": 13, "a": 7, "b": 8, "f": 12, "v": 11, "\\": 92, '"': 34, "'": 39}.items()}
    while i < len(body):
        c = body[i]
        if c == ord('"') or c in (10, 13):
            raise ValueError(f"unescaped {chr(c)!r} in {literal!r}")
        if c != ord("\\"):
            out.append(c)
            i += 1
            continue
        e = body[i + 1]
        if e in simple:
            out.append(simple[e])
            i += 2
        elif chr(e).isdigit():
            digits = re.match(rb"\d{1,3}", body[i + 1:i + 4]).group()
            if int(digits) > 255:
                raise ValueError(literal)
            out.append(int(digits))
            i += 1 + len(digits)
        elif e == ord("u"):
            end = body.index(b"}", i)
            out += chr(int(body[i + 3:end], 16)).encode("utf-8", "surrogatepass")
            i = end + 1
        else:
            raise ValueError(f"invalid escape \\{chr(e)} in {literal!r}")
    return bytes(out)


def lua_bytes(chunk):
    """What a real Lua makes of `chunk` (a Lua expression giving a list of strings): each as hex."""
    with tempfile.NamedTemporaryFile("w", suffix=".lua", encoding="utf-8", errors="surrogatepass") as f:
        f.write("for _, s in ipairs(" + chunk + ") do print((s:gsub('.', function(c) return string.format('%02x', c:byte()) end))) end\n")
        f.flush()
        r = subprocess.run([LUA, f.name], capture_output=True, text=True, timeout=10)
    if r.returncode:
        raise AssertionError(r.stderr)
    return [bytes.fromhex(l) for l in r.stdout.splitlines()]


class Quote(unittest.TestCase):
    def test_own_reader(self):
        for s in SAMPLES:
            self.assertEqual(read(quote(s)), raw(s), repr(s))

    def test_unquote_reads_what_quote_writes(self):
        # drift-displays reads monitors.lua's strings back for its display profiles.
        for s in SAMPLES:
            self.assertEqual(unquote(quote(s)), s, repr(s))
        self.assertEqual(unquote("'it\\'s \\x41\\65'"), "it's AA")
        for bad in ("plain", '"open', '"a"b"', '"\\q"', "1"):
            self.assertIsNone(unquote(bad), bad)

    @unittest.skipUnless(LUA, "no lua here")
    def test_real_lua(self):
        self.assertEqual(lua_bytes("{" + ", ".join(quote(s) for s in SAMPLES) + "}"), [raw(s) for s in SAMPLES])

    @unittest.skipUnless(LUA, "no lua here")
    def test_json_quoting_was_not_lua(self):
        # What the generators wrote before: Lua refuses it.
        with self.assertRaises(AssertionError):
            lua_bytes('{ "\\u0001" }')

    def test_apply_writes_lua_strings(self):
        values = {"a": SAMPLES[3], "b": SAMPLES[7], "c": SAMPLES[9]}
        table = lua(values)
        literals = re.findall(r'^\t\w+ = (".*"),$', table, re.M)
        self.assertEqual([read(l) for l in literals], [raw(v) for v in values.values()])
        if LUA:
            self.assertEqual(lua_bytes(f"(function() local t = {table} return {{ t.a, t.b, t.c }} end)()"), [raw(v) for v in values.values()])

    def test_displays_writes_lua_strings(self):
        loader = importlib.machinery.SourceFileLoader("drift_displays_quote", str(REPO / "bin/drift-displays"))
        tool = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
        loader.exec_module(tool)
        with tempfile.TemporaryDirectory() as d:
            tool.lua = Path(d) / "monitors.lua"
            name = 'Odd "Panel" \\ \x01 Ü 1'
            m = {"name": "DP-1", "description": name + " (DP-1)", "width": 2560, "height": 1440, "refreshRate": 60.0,
                 "x": 0, "y": 0, "scale": 1.0, "transform": 0}
            mirror = dict(m, name="DP-2", description="Mirror \x02 (DP-2)", id=2)
            rule = tool.rule_of(dict(m, mirrorOf="2"), 0, [mirror])
            line = tool.render(rule)
        self.assertEqual(read(rule["output"]), raw("desc:" + name))
        self.assertEqual(read(rule["mirror"]), raw("desc:Mirror \x02"))
        if LUA:
            got = lua_bytes("(function() local r local hl = { monitor = function(t) r = t end } " + line + " return { r.output, r.mirror } end)()")
            self.assertEqual(got, [raw("desc:" + name), raw("desc:Mirror \x02")])


if __name__ == "__main__":
    unittest.main()
