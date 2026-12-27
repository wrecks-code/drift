.pragma library

// drift · Launcher's calculator. Plain arithmetic is worked out here (no eval, no process, so the
// row is there with the keystroke); units, currencies and the rest go to qalc when it is installed.

var FUNCTIONS = { sqrt: Math.sqrt, abs: Math.abs, sin: Math.sin, cos: Math.cos, tan: Math.tan, ln: Math.log, log: Math.log10, exp: Math.exp, round: Math.round, floor: Math.floor, ceil: Math.ceil };
var CONSTANTS = { pi: Math.PI, "π": Math.PI, e: Math.E };
// qalc can run programs and write files; nothing that names one of these ever reaches it.
var UNSAFE = /command|plot|load|save|export|store|assign|:=/i;

function tokens(text) {
    const out = [];
    const re = /\s*(?:((?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?)|([a-zπ]+)|(\*\*|[-+*/^%()]))/iy;
    const s = text.replace(/\s+$/, "");
    while (re.lastIndex < s.length) {
        const m = re.exec(s);
        if (!m)
            return null;
        if (m[1] !== undefined)
            out.push({ n: Number(m[1]) });
        else if (m[2] !== undefined)
            out.push({ w: m[2].toLowerCase() });
        else
            out.push({ o: m[3] === "**" ? "^" : m[3] });
    }
    return out;
}

// { value, ops } or null. `ops` counts operators and functions: a lone number is not a sum.
function evaluate(text) {
    const t = tokens(String(text));
    if (!t || t.length === 0 || t.length > 100)
        return null;
    let i = 0;
    let ops = 0;
    const fail = () => {
        throw new Error("not arithmetic");
    };
    const isOp = (o, at) => t[at ?? i]?.o === o;
    const take = o => isOp(o) ? (i++, true) : false;
    const startsValue = at => {
        const k = t[at];
        return !!k && (k.n !== undefined || k.o === "(" || (k.w !== undefined && k.w !== "of"));
    };

    function primary() {
        const k = t[i++];
        if (!k)
            fail();
        if (k.n !== undefined)
            return k.n;
        if (k.o === "(") {
            const v = sum();
            if (!take(")"))
                fail();
            return v;
        }
        if (k.w !== undefined && Object.prototype.hasOwnProperty.call(CONSTANTS, k.w))
            return CONSTANTS[k.w];
        if (k.w !== undefined && Object.prototype.hasOwnProperty.call(FUNCTIONS, k.w) && isOp("(")) {
            ops++;
            return FUNCTIONS[k.w](primary());
        }
        return fail();
    }
    // "%" is a percentage unless a value follows, then it is the remainder.
    function postfix() {
        let v = primary();
        let percent = false;
        if (isOp("%") && !startsValue(i + 1)) {
            i++;
            percent = true;
            v /= 100;
        }
        return { v: v, percent: percent };
    }
    function factor() {
        if (take("-")) {
            const f = factor();
            return { v: -f.v, percent: f.percent };
        }
        if (take("+"))
            return factor();
        const base = postfix();
        if (!take("^"))
            return base;
        ops++;
        return { v: Math.pow(base.v, factor().v), percent: false };
    }
    function product() {
        let a = factor();
        for (;;) {
            if (take("*") || (t[i]?.w === "of" && a.percent && ++i))
                a = { v: a.v * factor().v, percent: false };
            else if (take("/"))
                a = { v: a.v / factor().v, percent: false };
            else if (take("%"))
                a = { v: a.v % factor().v, percent: false };
            else if (t[i] && (t[i].o === "(" || (t[i].w !== undefined && t[i].w !== "of"))) {
                a = { v: a.v * factor().v, percent: false };
                continue;
            } else
                return a;
            ops++;
        }
    }
    // "200 + 10%" is 220, as on a pocket calculator.
    function sum() {
        let v = product().v;
        for (;;) {
            const sign = take("+") ? 1 : take("-") ? -1 : 0;
            if (!sign)
                return v;
            ops++;
            const b = product();
            v += sign * (b.percent ? v * b.v : b.v);
        }
    }

    try {
        const value = sum();
        return i === t.length && isFinite(value) ? { value: value, ops: ops } : null;
    } catch (err) {
        return null;
    }
}

function format(v) {
    const n = Number(v.toPrecision(12));
    return String(n === 0 ? 0 : n);
}

// What the query asks the calculator, or null.
//   explicit: it starts with "="
//   value: the result when it is plain arithmetic, else ""
//   ask: the expression for qalc when it is not
function detect(query) {
    const q = String(query).trim();
    const explicit = q.startsWith("=");
    const expr = q.replace(/^=/, "").replace(/=$/, "").trim().replace(/×/g, "*").replace(/÷/g, "/").replace(/−/g, "-").replace(/(\d),(\d)/g, "$1.$2");
    if (expr === "" || expr.length > 200)
        return explicit ? { expr: expr, explicit: true, value: "", ask: "" } : null;
    // A date is not a subtraction.
    const own = !explicit && /^\d{4}-\d{1,2}-\d{1,2}$/.test(expr) ? null : evaluate(expr);
    if (own && (explicit || own.ops > 0))
        return { expr: expr, explicit: explicit, value: format(own.value), ask: "" };
    // Unasked, only "<number><unit> to|in <unit>".
    const conversion = /^-?\d+(\.\d+)?\s*[^\s\d]\S{0,11}\s+(to|in)\s+[^\s\d]\S{0,11}$/i.test(expr);
    if (own || UNSAFE.test(expr) || !(explicit || conversion))
        return explicit ? { expr: expr, explicit: true, value: "", ask: "" } : null;
    return { expr: expr, explicit: explicit, value: "", ask: forQalc(expr) };
}

// qalc reads "in" as inches and splits "5 km to miles" into miles, yards and inches; "to -mi"
// keeps one unit.
function forQalc(expr) {
    let s = expr;
    if (!/\sto\s/i.test(s))
        s = s.replace(/\s+in\s+(\S+)$/i, " to $1");
    return s.replace(/(\sto\s+)(?!(?:hex|bin|oct|dec|base|time|utc)\b)([^\s\d?+-]\S*)$/i, "$1-$2");
}

// qalc's terse output as a result, "" when it is none. Unasked, only "<number> <unit>" counts:
// words qalc half understands come back as long unit products.
function fromQalc(text, ask, explicit) {
    const lines = String(text).split("\n").map(l => l.trim()).filter(l => l !== "" && !/^(error|warning):/i.test(l));
    if (lines.length !== 1)
        return "";
    const out = lines[0].replace(/−/g, "-");
    const bare = s => s.replace(/\s+/g, "").toLowerCase();
    if (bare(out) === bare(ask))
        return "";
    if (!explicit && !/^(?:[^\s\d()·+-]{1,3}\s?)?-?[\d.,]+(?:E-?\d+)?(?:\s?[^\s\d()·+]{1,12})?$/.test(out))
        return "";
    return out;
}
