.pragma library

// The launcher's file search: plocate (Arch `plocate`, Ubuntu `plocate`; the index is the system's
// updatedb timer). Tests: tests/unit/launcher.test.mjs.

// Hits asked of plocate per folder; each folder is its own query, so system files and hidden
// folders elsewhere (~/.cache) cannot use them up.
const FETCH = 400;

// The folders searched: user-dirs.dirs key -> the English folder name used when the file lacks it.
const DIRS = { DOCUMENTS: "Documents", DOWNLOAD: "Downloads", PICTURES: "Pictures", VIDEOS: "Videos", MUSIC: "Music", DESKTOP: "Desktop" };

// The searched folders (each ending in "/") from the text of ~/.config/user-dirs.dirs, so Dokumente
// and Bilder are found. Lines are XDG_<NAME>_DIR="$HOME/<path>"; one that is missing, outside
// $HOME or is $HOME itself (xdg-user-dirs' "disabled") falls back to the English name.
function roots(text, home) {
    const found = {};
    // exec loop, not matchAll: Quickshell's JS engine (QV4) has no String.prototype.matchAll.
    const re = /^\s*XDG_([A-Z]+)_DIR\s*=\s*"([^"]*)"/gm;
    const src = String(text);
    for (let m = re.exec(src); m; m = re.exec(src)) {
        const path = m[2].replace(/^\$HOME(?=\/|$)/, home);
        if (path.startsWith(home + "/") && path.length > home.length + 1)
            found[m[1]] = path.replace(/\/+$/, "");
    }
    const out = [];
    for (const k of Object.keys(DIRS)) {
        const r = (found[k] || home + "/" + DIRS[k]) + "/";
        if (out.indexOf(r) < 0)
            out.push(r);
    }
    return out;
}

// plocate globs: * ? [ and \ in the query must match themselves.
function escapeGlob(q) {
    return String(q).replace(/[*?[\\]/g, "\\$&");
}

// One plocate run per folder (-i: ignore case, -l: stop after n hits). The pattern is the folder
// with the query anywhere below it; parse() then keeps the hits whose file name has the query.
// It sits after -- so it is never an option.
function command(query, roots) {
    const script = 'q=$1; shift; for r; do plocate -i -l "$FETCH" -- "$r*$q*"; done';
    return ["env", "FETCH=" + FETCH, "sh", "-c", script, "sh", escapeGlob(query), ...roots];
}

// plocate prints one path per line. Keeps the files under `roots` (folders ending in "/"), none
// in a hidden folder or hidden themselves, at most `limit`. With `query`, the file name (not a
// folder above it) must contain it.
function parse(text, roots, limit, query) {
    const out = [];
    const q = query ? String(query).toLowerCase() : "";
    for (const p of String(text).split("\n")) {
        if (p && roots.some(r => p.startsWith(r)) && !p.includes("/.") && out.indexOf(p) < 0
                && (!q || p.slice(p.lastIndexOf("/") + 1).toLowerCase().includes(q)))
            out.push(p);
        if (out.length >= limit)
            break;
    }
    return out;
}
