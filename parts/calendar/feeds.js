.pragma library

// drift · Calendar's feeds file, ~/.config/drift/calendar-url: one feed per line, "URL" or
// "URL name", # a comment, as drift-calendar reads it. The page never shows an address whole.

function parse(text) {
    var out = [];
    String(text || "").split("\n").forEach(function (line) {
        line = line.trim();
        if (line === "" || line[0] === "#")
            return;
        var i = line.indexOf(" ");
        out.push(i < 0 ? { source: line, name: "" } : { source: line.slice(0, i), name: line.slice(i + 1).trim() });
    });
    return out;
}

function text(list) {
    return list.map(function (f) {
        return (f.source + " " + (f.name || "")).trim() + "\n";
    }).join("");
}

// A new feed from what was typed: the address (spaces trimmed, webcal kept), its name; null if empty.
function entry(address, name) {
    var a = String(address || "").trim();
    if (a === "")
        return null;
    return { source: a, name: String(name || "").replace(/\s+/g, " ").trim() };
}

// The host of an address and dots for the rest (the path is the secret), a file's own name.
function masked(source) {
    var m = /^(https?|webcal):\/\/([^/?#]+)/i.exec(source);
    if (m)
        return m[2].replace(/^[^@]*@/, "") + "/ ••••••";
    var parts = source.split("/");
    return "File " + parts[parts.length - 1];
}

// drift-calendar --test's output as one line per feed.
function testLines(out) {
    try {
        return JSON.parse(out).feeds.map(function (f) {
            return f.name + ": " + (f.error ? f.error : f.events + (f.events === 1 ? " event" : " events"));
        });
    } catch (e) {
        return ["The test did not run"];
    }
}
