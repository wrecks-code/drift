"""A Python string as a Lua 5.4 string literal, for every file Drift writes for Hyprland's Lua
config (`drift apply`'s *-settings.lua, drift-displays' monitors.lua). JSON's quoting is not Lua's
(`\\u0001` is an error in Lua), so a settings value or a monitor's description with a control
character would break the file. Standard library only: drift-displays imports it too."""

ESCAPES = {"\\": "\\\\", '"': '\\"', "\n": "\\n", "\r": "\\r", "\t": "\\t"}


def quote(s):
    """`s` in double quotes. Control characters as \\ddd (three digits, so a digit after one stays a
    digit), other text as UTF-8; a code point UTF-8 can't carry (a lone surrogate from JSON) as
    \\u{XXXX}, which Lua 5.4 reads to the same bytes Python's surrogatepass writes."""
    out = []
    for c in str(s):
        if c in ESCAPES:
            out.append(ESCAPES[c])
        elif c < " " or c == "\x7f":
            out.append(f"\\{ord(c):03d}")
        elif 0xD800 <= ord(c) <= 0xDFFF:
            out.append(f"\\u{{{ord(c):X}}}")
        else:
            out.append(c)
    return '"' + "".join(out) + '"'


UNESCAPES = {"n": "\n", "r": "\r", "t": "\t", "a": "\a", "b": "\b", "f": "\f", "v": "\v", "\\": "\\", '"': '"', "'": "'", "\n": "\n"}


def unquote(source):
    """A Lua short string literal ("…" or '…') as the text it stands for; None for anything else.
    The escapes `quote` writes and the others of Lua 5.4: \\ddd, \\xXX, \\u{XXX}, \\z."""
    import re
    source = source.strip()
    if len(source) < 2 or source[0] not in "\"'" or source[-1] != source[0]:
        return None
    body, out, i = source[1:-1], bytearray(), 0
    while i < len(body):
        c = body[i]
        if c == source[0]:
            return None
        if c != "\\":
            out += c.encode("utf-8", "surrogatepass")
            i += 1
            continue
        nxt = body[i + 1:i + 2]
        digits = re.match(r"\d{1,3}", body[i + 1:])
        hexa = re.match(r"x([0-9A-Fa-f]{2})", body[i + 1:])
        code = re.match(r"u\{([0-9A-Fa-f]+)\}", body[i + 1:])
        if digits:
            out.append(int(digits.group(0)) & 0xFF)
            i += 1 + len(digits.group(0))
        elif hexa:
            out.append(int(hexa.group(1), 16))
            i += 4
        elif code:
            out += chr(int(code.group(1), 16)).encode("utf-8", "surrogatepass")
            i += 1 + len(code.group(0))
        elif nxt == "z":
            i += 2
            while i < len(body) and body[i].isspace():
                i += 1
        elif nxt in UNESCAPES:
            out += UNESCAPES[nxt].encode()
            i += 2
        else:
            return None
    return out.decode("utf-8", "surrogatepass")
