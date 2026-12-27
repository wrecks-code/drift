.pragma library

// The settings search: what a page file says, read as a tree of QML objects
// (`index`), and what a query finds on the pages (`search`). Pure functions
// (tests/unit/settingsnav.test.mjs), for the settings app's side list and the launcher; the files
// are read by SearchIndex.qml.

// The fields of a page that `search` and SearchIndex.qml read (`file`: its page), from a part with
// a page (kit/qs/Parts: part.json + id); the app's sidebar entry (nav.js `entry`) has them too.
function pageEntry(part) {
    return { id: part.store, part: part.id, name: part.name, file: part.page || "", what: part.what || "", keywords: part.keywords || [], rowKeywords: part.rowKeywords || {} };
}

// ---- The search index of a page ----
// A page file is read as a tree of QML objects (`parse`), not as loose text, so a hit knows its
// row, its card and whether something hides it. Only the kit's rows and cards count (types named
// Drift…): a plain Text or Rectangle is drawing, and nothing under a `preview:` is indexed (the
// stand-in texts of tiles and miniatures are no settings).

// The properties whose text a person reads; `labels` is a kit row's own word list (DriftMonitors).
var textProps = ["title", "text", "label", "hint", "description", "subtitle", "placeholderText", "labels"];

// The QML of a page as { type, props: { name: expression }, children: [node], on: property name
// it is the value of ("" for a plain child) }. Comments and functions are left out. Throws on
// something it cannot read; `index` then falls back to nothing.
function parse(qml) {
    var s = String(qml || ""), i = 0, n = s.length;
    var ws = function () {
        for (;;) {
            while (i < n && /[\s;]/.test(s[i]))
                i++;
            if (s.startsWith("//", i)) {
                while (i < n && s[i] !== "\n")
                    i++;
            } else if (s.startsWith("/*", i)) {
                var e = s.indexOf("*/", i + 2);
                i = e < 0 ? n : e + 2;
            } else {
                return;
            }
        }
    };
    var word = function () {
        var m = /^[A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)*/.exec(s.slice(i, i + 200));
        if (!m)
            throw new Error("QML: no name at " + i);
        i += m[0].length;
        return m[0];
    };
    // Skips a string or template literal starting at i.
    var str = function () {
        var q = s[i++];
        while (i < n && s[i] !== q) {
            if (s[i] === "\\")
                i++;
            i++;
        }
        i++;
    };
    // An expression up to the end of its line (or `;`/`}` outside brackets); a line ending in an
    // operator, or a next line starting with one, goes on.
    var expr = function () {
        var from = i, depth = 0;
        while (i < n) {
            var c = s[i];
            if (c === '"' || c === "'" || c === "`") {
                str();
                continue;
            }
            if (s.startsWith("//", i)) {
                while (i < n && s[i] !== "\n")
                    i++;
                continue;
            }
            if (c === "(" || c === "[" || c === "{")
                depth++;
            else if (c === ")" || c === "]" || c === "}") {
                if (depth === 0)
                    break;
                depth--;
            } else if (depth === 0 && c === ";")
                break;
            else if (depth === 0 && c === "\n") {
                var before = s.slice(from, i).replace(/\/\/.*$/, "").trim();
                var after = /^\s*(\S)/.exec(s.slice(i, i + 200));
                if (!/[?:+\-*\/&|,.=<>!(]$/.test(before) && !(after && /[?:+\-*\/&|.]/.test(after[1]) && !s.startsWith("//", i + after[0].length - 1)))
                    break;
            }
            i++;
        }
        return s.slice(from, i).trim();
    };
    var skipBlock = function () {
        while (i < n && s[i] !== "{")
            i++;
        i++;
        var depth = 1;
        while (i < n && depth > 0) {
            var c = s[i];
            if (c === '"' || c === "'" || c === "`") {
                str();
                continue;
            }
            if (s.startsWith("//", i)) {
                while (i < n && s[i] !== "\n")
                    i++;
                continue;
            }
            if (c === "{")
                depth++;
            else if (c === "}")
                depth--;
            i++;
        }
    };
    var object = function (type, on) {
        var node = { type: type, props: {}, children: [], on: on || "" };
        ws();
        if (s[i] !== "{")
            throw new Error("QML: { expected at " + i);
        i++;
        for (;;) {
            ws();
            if (i >= n)
                throw new Error("QML: } missing");
            if (s[i] === "}") {
                i++;
                return node;
            }
            var w = word();
            if (w === "function" || w === "enum") {
                skipBlock();
                continue;
            }
            if (w === "signal") {
                expr();
                continue;
            }
            if (w === "component") {
                ws();
                word();
                ws();
                i++; // ":"
                ws();
                object(word(), "component"); // a type for later, not a row on the page
                continue;
            }
            if (w === "readonly" || w === "required" || w === "default" || w === "property") {
                while (w !== "property")
                    ws(), w = word();
                ws();
                word();
                if (s[i] === "<") { // list<Item>
                    i = s.indexOf(">", i) + 1;
                }
                ws();
                w = word();
                while (s[i] === " " || s[i] === "\t")
                    i++;
                if (s[i] !== ":") // declared without a value
                    continue;
            }
            ws();
            if (s[i] === "{") {
                node.children.push(object(w, ""));
            } else if (s[i] === ":") {
                i++;
                var m = /^\s*([A-Z][\w.]*)\s*\{/.exec(s.slice(i, i + 200));
                if (m) {
                    ws();
                    var t = word();
                    node.children.push(object(t, w));
                } else {
                    node.props[w] = expr();
                }
            } else if (/^\s*on\s+[\w.]+\s*\{/.test(s.slice(i, i + 200))) { // Behavior on x { }
                word();
                ws();
                word();
                node.children.push(object(w, ""));
            } else {
                throw new Error("QML: cannot read at " + i + ": " + JSON.stringify(s.slice(i - 60, i + 30)));
            }
        }
    };
    s = s.replace(/^\s*(?:import|\.pragma|\.import)\b.*$/gm, "");
    ws();
    return object(word(), "");
}

// The text of a string literal "…" (escapes undone).
function unquote(lit) {
    return lit.slice(1, -1).replace(/\\(.)/g, "$1");
}

// The texts a person can read in an expression: a plain literal, both branches of `a ? "x" : "y"`,
// the values of an object literal, what a block returns; never a key handed to a function
// (`page.v("format")`) or a value compared with (`=== "custom"`).
function literals(e) {
    var out = [], re = /"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'/g, m;
    while ((m = re.exec(e)) !== null) {
        var before = e.slice(0, m.index).replace(/\s+$/, ""), after = e.slice(m.index + m[0].length).replace(/^\s+/, "");
        if (/^[=!]=/.test(after) || /[=!]=$/.test(before))
            continue;
        if (before !== "" && !/(?:[?:+]|\|\||return)$/.test(before))
            continue;
        out.push(unquote(m[0]));
    }
    return out;
}

// A literal "…" as a whole expression, or "".
function plain(e) {
    return /^"(?:[^"\\]|\\.)*"$/.test(e || "") ? unquote(e) : "";
}

// "customFormat" → "Custom format".
function humanize(k) {
    var w = String(k).replace(/([a-z0-9])([A-Z])/g, "$1 $2").toLowerCase();
    return w.charAt(0).toUpperCase() + w.slice(1);
}

// Says in words what the `visible:` lines over a row ask for, with the names the page gives its
// keys and values: "shown when Format is Your own", "shown when the switch at the top is on and
// Sound is not Off". A part it cannot read makes it "shown only in some cases".
function condition(conds, rowOf, pageProps, depth) {
    pageProps = pageProps || {};
    depth = depth || 0;
    var said = [];
    for (var c = 0; c < conds.length; c++) {
        var e = String(conds[c]).trim();
        if (/\|\|/.test(e))
            return "shown only in some cases";
        var parts = e.split(/\s*&&\s*/);
        for (var k = 0; k < parts.length; k++) {
            var p = parts[k].replace(/^\((.*)\)$/, "$1").trim(), m, s = "";
            // A property of the page (`page.rotating`, `readonly property bool rotating: v("rotate")`)
            // stands for what it says.
            var own = /^(!?)page\.(\w+)$/.exec(p), def = own && own[2] !== "on" ? pageProps[own[2]] : undefined;
            if (def !== undefined && depth < 3) {
                def = String(def).replace(/(^|[^.\w])v\(/g, "$1page.v(").trim();
                if (own[1] && !/^page\.v\("\w+"\)$/.test(def))
                    return "shown only in some cases";
                var inner = condition([own[1] + def], rowOf, pageProps, depth + 1);
                if (inner.indexOf("shown when ") !== 0)
                    return inner;
                inner.slice(11).split(" and ").forEach(function (x) {
                    if (said.indexOf(x) < 0)
                        said.push(x);
                });
                continue;
            }
            if (p === "page.on")
                s = "the switch at the top is on";
            else if (p === "Power.isLaptop")
                s = "this is a laptop";
            else if ((m = /^(!?)page\.v\("(\w+)"\)$/.exec(p)))
                s = keyName(m[2], rowOf) + (m[1] ? " is off" : " is on");
            else if ((m = /^page\.v\("(\w+)"\)\s*(===|!==)\s*"([^"]*)"$/.exec(p)))
                s = keyName(m[1], rowOf) + (m[2] === "===" ? " is " : " is not ") + valueName(m[1], m[3], rowOf);
            else
                return "shown only in some cases";
            if (said.indexOf(s) < 0)
                said.push(s);
        }
    }
    return "shown when " + said.join(" and ");
}
function keyName(key, rowOf) {
    var r = rowOf[key];
    return (r && (plain(r.props.text) || plain(r.props.title))) || humanize(key);
}
function valueName(key, value, rowOf) {
    var r = rowOf[key], o = r ? String(r.props.options || "") : "";
    var esc = value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    var m = new RegExp('\\{\\s*label:\\s*"([^"]*)"\\s*,\\s*value:\\s*"' + esc + '"').exec(o) || new RegExp('\\{\\s*value:\\s*"' + esc + '"\\s*,\\s*label:\\s*"([^"]*)"').exec(o);
    if (!m && value === "off" && r && r.type === "DriftSegments")
        m = [0, "Off"];
    return m ? m[1] : humanize(value);
}

// A row bound to a key the part declares (part.json `settings`) and that does not set its
// own text or options: the declaration's, written into the tree as the page would have written them.
function withDeclared(node, declared) {
    var d = declared && declared[plain(node.props.key)];
    if (d) {
        if (node.props.text === undefined && d.label !== undefined)
            node.props.text = JSON.stringify(d.label);
        if (node.props.options === undefined && Array.isArray(d.options))
            node.props.options = "[" + d.options.map(function (o) {
                return "{ value: " + JSON.stringify(o.value) + ", label: " + JSON.stringify(o.label) + " }";
            }).join(", ") + "]";
    }
    node.children.forEach(function (c) { withDeclared(c, declared); });
    return node;
}

// What search finds on a page: [{ text, mark, card, when }]. `text` is what matched, `mark` the
// row's own fixed text that App.qml reveal() looks for, `card` the title of its card (reveal()
// rings the card where the row has no fixed text or is hidden), `when` what shows a hidden row.
// `opts.kit`: { Type: qml } kit rows whose own words count on every page that uses them;
// `opts.consts`: { "W.modes": [...] } option lists a page names instead of writing them out;
// `opts.declared`: the part's declared keys (part.json `settings`).
function index(qml, opts) {
    opts = opts || {};
    var root;
    try {
        root = withDeclared(parse(qml), opts.declared);
    } catch (err) {
        return [];
    }
    var kit = {};
    Object.keys(opts.kit || {}).forEach(function (t) {
        try {
            kit[t] = parse(opts.kit[t]);
        } catch (err) {}
    });
    // The row of each key, for naming keys and values in a condition.
    var rowOf = {};
    (function keys(node) {
        var k = plain(node.props.key);
        if (k && !rowOf[k])
            rowOf[k] = node;
        node.children.forEach(keys);
    })(root);
    var out = [], seen = {};
    var add = function (text, mark, card, when) {
        text = String(text).trim();
        if (text.length <= 2 || (!mark && !card) || seen[text + "|" + card])
            return;
        seen[text + "|" + card] = true;
        out.push({ text: text, mark: mark, card: card, when: when });
    };
    var walk = function (node, card, mark, conds) {
        if (node.on === "preview" || node.on === "component")
            return;
        var own = kit[node.type];
        var props = own ? Object.assign({}, own.props, node.props) : node.props;
        var children = own ? node.children.concat(own.children) : node.children;
        var drift = /^Drift/.test(node.type);
        if (node.props.visible)
            conds = conds.concat([node.props.visible]);
        if (node.type === "DriftCard") {
            card = plain(props.title) || card;
            mark = "";
        }
        var fixed = plain(props.title) || plain(props.text) || plain(props.label);
        if (drift && fixed && node.type !== "DriftCard")
            mark = fixed;
        var when = conds.length ? condition(conds, rowOf, root.props) : "";
        if (drift) {
            textProps.forEach(function (p) {
                if (props[p] === undefined)
                    return;
                var words = literals(props[p]);
                // A kit row picking one thing (DriftMonitors `single: true`) shows only its first word.
                if (p === "labels" && String(node.props.single).trim() === "true")
                    words = words.slice(0, 1);
                // One with `custom: true` has no mode row: only the monitors' own switches.
                if (p === "labels" && String(node.props.custom).trim() === "true")
                    words = [];
                words.forEach(function (t) { add(t, mark, card, when); });
            });
            Object.keys(props).forEach(function (p) {
                if (textProps.indexOf(p) >= 0)
                    return;
                var e = String(props[p]).trim(), m;
                if (opts.consts && opts.consts[e])
                    e = JSON.stringify(opts.consts[e]);
                // An option list the page keeps elsewhere: a value of one of its JS modules
                // (`Idle.LID`, `Clock.CHOICES.map(…)`) or a property of the page (`page.times`).
                else if ((m = /^(\w+)\.(\w+)\b/.exec(e)) && opts.modules && opts.modules[m[1]])
                    e = moduleValue(opts.modules[m[1]], m[2]) + " " + e;
                else if ((m = /^page\.(\w+)\b/.exec(e)) && root.props[m[1]] !== undefined)
                    e = root.props[m[1]] + " " + e;
                var re = /\b(?:label|text|title)"?\s*:\s*("(?:[^"\\]|\\.)*")/g;
                while ((m = re.exec(e)) !== null)
                    add(unquote(m[1]), mark, card, when);
            });
        }
        children.forEach(function (c) { walk(c, card, mark, conds); });
    };
    walk(root, "", "", []);
    return out;
}

// The kit rows that bring their own words, by type (their text and, in changed.js, their values).
var kitLabels = { DriftSizeRow: "Size", DriftMonitors: "Monitors", DriftTitleWidthRow: "Widest title" };

// What a page's rows say of each key (the Changed page): { key: { label, card, type,
// unit, options: [{ value, label }] } }, from the first row with that key and its declaration
// (part.json `settings`); a key with no row has its declaration alone. `label` is the card's title
// where a row has no text of its own (tiles), "" where nothing names the key.
// `modules`: { alias: source } of the page's `jsImports`, for option lists kept there.
function rows(qml, declared, modules) {
    var out = {};
    var root;
    try {
        root = withDeclared(parse(qml), declared);
    } catch (err) {
        root = { props: {}, children: [] };
    }
    (function keys(node, card) {
        var k = plain(node.props.key);
        if (node.type === "DriftCard")
            card = plain(node.props.title);
        if (k && out[k] === undefined)
            out[k] = {
                label: plain(node.props.text) || plain(node.props.title) || (declared && declared[k] || {}).label || kitLabels[node.type] || literals(node.props.text || "")[0] || card,
                card: card,
                type: node.type,
                unit: plain(node.props.unit),
                options: optionPairs(node.props.options, root.props, modules)
            };
        node.children.forEach(function (c) { keys(c, card); });
    })(root, "");
    Object.keys(declared || {}).forEach(function (k) {
        var d = declared[k], r = out[k] = out[k] || { label: "", card: "", type: "", unit: "", options: [] };
        r.label = r.label || d.label || "";
        r.unit = r.unit || d.unit || "";
        if (r.options.length === 0 && Array.isArray(d.options))
            r.options = d.options;
    });
    return out;
}

// The { value, label } pairs written out in an option list: in the expression itself, or in the
// page property (`page.times`) or JS module value (`Idle.LID`) it names.
function optionPairs(expr, pageProps, modules) {
    var e = String(expr || ""), src = e, m, re = /\b(\w+)\.(\w+)\b/g;
    while ((m = re.exec(e)) !== null)
        src += " " + (m[1] === "page" ? pageProps[m[2]] || "" : modules && modules[m[1]] ? moduleValue(modules[m[1]], m[2]) : "");
    var out = [], str = '"(?:[^"\\\\]|\\\\.)*"', val = "(" + str + "|-?[\\d.]+|true|false)";
    var pair = new RegExp('"?value"?:\\s*' + val + '\\s*,\\s*"?label"?:\\s*(' + str + ')|"?label"?:\\s*(' + str + ')\\s*,\\s*"?value"?:\\s*' + val, "g");
    while ((m = pair.exec(src)) !== null)
        out.push({ value: JSON.parse(m[1] || m[4]), label: unquote(m[2] || m[3]) });
    return out;
}

// {key: the row's label} of a page, the key in words when it has none.
function rowLabels(qml, declared) {
    var all = rows(qml, declared), out = {};
    Object.keys(all).forEach(function (k) { out[k] = all[k].label || humanize(k); });
    return out;
}

// The texts of `index` alone.
function strings(qml, opts) {
    return index(qml, opts).map(function (x) { return x.text; });
}

// What search compares: lower case, no hyphens ("Wi-Fi" is "wifi"), one spelling where British
// and American differ ("colour" is "color"), so the words people type find the page's own.
function fold(s) {
    return String(s || "").toLowerCase().replace(/colour/g, "color").replace(/centre/g, "center").replace(/behaviour/g, "behavior").replace(/grey/g, "gray").replace(/[-\u2010\u2011]/g, "");
}

// How many rows of one page the search lists under it.
var rowsPerPage = 3;

// Entries matching every word of `query` (case, hyphens and colour/color ignored), best first: in
// the name, then in what the part does or its `keywords` (part.json), then on its page (the words
// as typed, in a row, before them apart). `texts`: { entry id: [index items or strings] }. A row
// matches when every word is in its text, its `rowKeywords` (part.json, by the row's title, or the
// card's for a line with no row) or the page's name ("dock blur"); a page its description or
// keywords find lists its matching rows too. Each hit says where: { id, name, hit, when, mark,
// card, where, more } with `hit` the page's text that matched ("" for the page itself), `when`
// what shows it if its row is not always there ("shown when Format is Your own"); `mark`, `card`,
// `where` tell App.qml reveal() what to ring. A page lists up to `rowsPerPage` rows, one result
// each, together; all but its first say `more: true`.
function search(entries, texts, query) {
    var words = fold(query).split(/\s+/).filter(function (w) { return w !== ""; });
    if (words.length === 0)
        return [];
    var phrase = words.join(" ");
    var all = function (s) {
        s = fold(s);
        return words.every(function (w) { return s.indexOf(w) >= 0; });
    };
    var pages = [];
    entries.forEach(function (e, n) {
        var head = { id: e.id, name: e.name, hit: "", when: "", mark: "", card: "", where: "", more: false };
        if (all(e.name)) {
            pages.push({ score: 3, n: n, rows: [head] });
            return;
        }
        // What the part does or its keywords match: the page leads, with its rows that match.
        var described = all(e.name + " " + e.what + " " + (e.keywords || []).join(" "));
        var rowWords = e.rowKeywords || {};
        var seen = {}, rows = [];
        (texts[e.id] || []).forEach(function (x, i) {
            if (typeof x === "string")
                x = { text: x, mark: x, card: "", when: "" };
            // A row's own keywords, by its title; a line with no row of its own takes its card's.
            var own = (rowWords[x.mark || x.card] || []).join(" ");
            if (!all(x.text + " " + own + " " + e.name))
                return;
            // A line with the words as typed, in a row, goes first ("low at" → "Low at").
            var score = fold(x.text + " " + own).indexOf(phrase) >= 0 ? 1.5 : 1;
            var key = x.mark + "|" + x.card + "|" + (x.where || "");
            if (seen[key] !== undefined) {
                if (score > rows[seen[key]].score)
                    rows[seen[key]] = { x: x, score: score, i: rows[seen[key]].i };
                return;
            }
            seen[key] = rows.length;
            rows.push({ x: x, score: score, i: i });
        });
        if (rows.length === 0) {
            if (described)
                pages.push({ score: 2, n: n, rows: [head] });
            return;
        }
        rows.sort(function (a, b) { return b.score - a.score || a.i - b.i; });
        pages.push({ score: described ? 2 : rows[0].score, n: n, rows: rows.slice(0, rowsPerPage).map(function (r, k) {
            return { id: e.id, name: e.name, hit: r.x.text, when: r.x.when || "", mark: r.x.mark || "", card: r.x.card || "", where: r.x.where || "", more: k > 0 };
        }) });
    });
    var out = [];
    pages.sort(function (a, b) { return b.score - a.score || a.n - b.n; }).forEach(function (p) {
        out = out.concat(p.rows);
    });
    return out;
}

// The JS modules a page imports whose values may hold its option lists: [{ alias, file }], the
// file as written (relative to the page). Its defaults.js holds none.
function jsImports(qml) {
    var out = [], re = /^\s*import\s+"([^"]+\.js)"\s+as\s+(\w+)/gm, m;
    while ((m = re.exec(String(qml || ""))) !== null)
        if (!/(^|\/)defaults\.js$/.test(m[1]))
            out.push({ alias: m[2], file: m[1] });
    return out;
}

// The source of `var|const|let <name> = …` in a JS module, up to its end; "" if it has none.
function moduleValue(js, name) {
    js = String(js || "");
    var m = new RegExp("(?:^|\\n)\\s*(?:var|const|let)\\s+" + name + "\\s*=\\s*").exec(js);
    if (!m)
        return "";
    var i = m.index + m[0].length, from = i, depth = 0;
    while (i < js.length) {
        var c = js[i];
        if (c === '"' || c === "'" || c === "`") {
            var q = c;
            i++;
            while (i < js.length && js[i] !== q)
                i += js[i] === "\\" ? 2 : 1;
        } else if (c === "(" || c === "[" || c === "{") {
            depth++;
        } else if (c === ")" || c === "]" || c === "}") {
            depth--;
        } else if (depth === 0 && (c === ";" || c === "\n")) {
            break;
        }
        i++;
    }
    return js.slice(from, i);
}

// Everything search finds on one entry's page: the page file, the kit rows it uses (`kit`: { Type:
// qml }, here DriftMonitors), and for a bar widget that folds (`display`: the QML of
// kit/DriftDisplayCard.qml, which the app puts above the page) that card's rows, marked
// `where: "display"` as they are not on the page itself. `modules`: { alias: source } of the
// page's `jsImports`, whose option lists count as the page's own. `declared`: the part's declared
// keys (part.json `settings`), the labels and options a row leaves to them.
function pageTexts(qml, kit, display, consts, modules, declared) {
    var own = index(qml, { kit: kit, consts: consts, modules: modules, declared: declared });
    if (!display)
        return own;
    return index(display, { consts: consts }).map(function (x) {
        return Object.assign({}, x, { where: "display" });
    }).concat(own);
}
