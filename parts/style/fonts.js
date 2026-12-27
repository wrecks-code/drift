.pragma library

// The fonts a page offers: which installed family answers to a name, and the list with the one in
// use always in it. `have` is Qt.fontFamilies().

// The installed family for a name: the exact one, else one that only adds words to it, whatever its
// spaces: "Inter" is "Inter Variable", "Fira Code" is "FiraCode Nerd Font", never
// "FiraCodeXY …". Of several the variable or plain Nerd Font build, then the shortest. "" for none.
function family(name, have) {
    if (have.indexOf(name) >= 0)
        return name;
    var want = squash(name);
    var found = have.filter(function (f) {
        var words = f.split(" ");
        for (var i = 1; i < words.length; i++)
            if (squash(words.slice(0, i).join(" ")) === want)
                return true;
        return squash(f) === want;
    });
    var rank = function (f) {
        return / (Variable|Nerd Font)$/.test(f) ? 0 : 1;
    };
    found.sort(function (a, b) {
        return rank(a) - rank(b) || a.length - b.length || (a < b ? -1 : 1);
    });
    return found.length > 0 ? found[0] : "";
}

function squash(name) {
    return String(name).toLowerCase().replace(/ /g, "");
}

// [{ value, label, detail, family }] for the installed of `fonts`
// ([[name, what sets it apart]]). The one that answers to `stored`
// keeps the stored name as its value, so it is the marked one; a stored font that is none of them
// leads the list, and says so when it is not installed.
function options(fonts, stored, have) {
    var used = family(stored, have);
    var out = [];
    fonts.forEach(function (n) {
        var f = family(n[0], have);
        if (f !== "")
            out.push({ value: f === used ? stored : f, label: n[0], detail: n[1], family: f });
    });
    if (!out.some(function (o) { return o.value === stored; }))
        out.unshift({ value: stored, label: stored, detail: used === "" ? "Not installed" : "", family: used || stored });
    return out;
}
