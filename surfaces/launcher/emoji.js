.pragma library

// drift · Launcher's ":" search: emoji from the distro's emoji-test.txt (deps.json: unicode-emoji),
// symbols from symbols.js.

// "1F44D ; fully-qualified # 👍 E0.6 thumbs up" -> { c: "👍", n: "thumbs up" }. Skin tones are
// left out: five more rows for every hand.
function parse(text) {
    const out = [];
    for (const line of String(text).split("\n")) {
        const m = line.match(/; fully-qualified\s*# (\S+) E\d+\.\d+ (.+)$/);
        if (m && !m[2].includes("skin tone"))
            out.push({ c: m[1], n: m[2].trim() });
    }
    return out;
}

// "→ right arrow" lines.
function parseSymbols(text) {
    return String(text).split("\n").map(l => l.trim()).filter(l => l !== "").map(l => {
        const at = l.indexOf(" ");
        return { c: l.slice(0, at), n: l.slice(at + 1) };
    });
}

function score(name, term, words) {
    const n = name.toLowerCase();
    if (n === term)
        return 4;
    if (n.startsWith(term))
        return 3;
    const parts = n.split(/[\s\-:,()]+/);
    if (words.every(w => parts.some(p => p.startsWith(w))))
        return 2;
    if (term.length >= 3 && words.every(w => n.includes(w)))
        return 1;
    return 0;
}

// The best `max`; equal matches keep the list's order. An empty term shows the start of the list.
function search(list, term, max) {
    const t = String(term).trim().toLowerCase();
    if (t === "")
        return list.slice(0, max);
    const words = t.split(/\s+/);
    const hits = [];
    for (let i = 0; i < list.length; i++) {
        const s = score(list[i].n, t, words);
        if (s)
            hits.push({ e: list[i], s: s, i: i });
    }
    hits.sort((a, b) => b.s - a.s || a.i - b.i);
    return hits.slice(0, max).map(h => h.e);
}
