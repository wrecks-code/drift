.pragma library
// App icons Qt draws smaller than they exist, for the IconFiles singleton.
// Qt's icon theme lookup uses only the scale-1 directories the hicolor index.theme lists. An app
// that installs its large picture only in a scaled directory (256x256@2) next to a small one
// (32x32, 128x128) gets the small one, scaled up and blurry. For such an icon IconFiles gives the
// large file itself, unless the icon theme (QS_ICON_THEME and the themes it inherits) has its own
// picture for it, which Qt then uses (themed apps keep their theme's look).
//
// And icons Qt does not find at all in a running process: it keeps the icon folders and each
// folder's icon-theme.cache as they were at its first lookup, and every miss for good. An app
// installed later has no icon there; IconFiles gives the file (`found`) and, for one that is not
// there yet, waits for it (`watchScript`).

// Lists the hicolor app icon files of every icon folder (~/.icons, XDG_DATA_HOME, XDG_DATA_DIRS):
// "F\t<path>" for each ("P\t<path>" for those in a data folder's pixmaps), and once
// "D\t<Directories=...>" of the first hicolor index.theme, the one Qt reads.
var listScript = 'IFS=:; d=0; for b in "$HOME/.icons" "${XDG_DATA_HOME:-$HOME/.local/share}/icons" $(printf %s "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}" | sed "s|:|/icons:|g; s|\\$|/icons|"); do h="$b/hicolor"; [ -d "$h" ] || continue; if [ $d = 0 ] && [ -f "$h/index.theme" ]; then d=1; printf "D\\t%s\\n" "$(sed -n "s/^Directories=//p" "$h/index.theme" | head -n1)"; fi; for f in "$h"/*/apps/*.png "$h"/*/apps/*.svg; do [ -e "$f" ] && printf "F\\t%s\\n" "$f"; done; done; for b in ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do for f in "$b"/pixmaps/*.png "$b"/pixmaps/*.svg; do [ -e "$f" ] && printf "P\\t%s\\n" "$f"; done; done; exit 0';

// Arguments: the icon theme, then icon names. Prints the names the theme or one it inherits
// (not hicolor) has a file for, in a folder its index.theme lists (as Qt looks them up).
var themeScript = 't0=$1; shift; IFS=:; bases="$HOME/.icons:${XDG_DATA_HOME:-$HOME/.local/share}/icons:$(printf %s "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}" | sed "s|:|/icons:|g; s|\\$|/icons|")"; todo=$t0; seen=:; while [ -n "$todo" ]; do t=${todo%%:*}; if [ "$todo" = "$t" ]; then todo=; else todo=${todo#*:}; fi; case $seen in *:"$t":*) continue;; esac; seen=$seen$t:; [ "$t" = hicolor ] && continue; dirs=; for b in $bases; do [ -f "$b/$t/index.theme" ] || continue; inh=$(sed -n "s/^Inherits=//p" "$b/$t/index.theme" | head -n1 | tr , :); [ -n "$inh" ] && todo=${todo:+$todo:}$inh; dirs=$(sed -n "s/^Directories=//p" "$b/$t/index.theme" | head -n1 | tr , :); break; done; [ -n "$dirs" ] || continue; for n; do for b in $bases; do [ -d "$b/$t" ] || continue; for d in $dirs; do if [ -e "$b/$t/$d/$n.svg" ] || [ -e "$b/$t/$d/$n.png" ]; then printf "%s\\n" "$n"; continue 3; fi; done; done; done; done';

// Argument: watchFor's pattern. Ends with code 0 when a file or folder of that name appears where
// listScript looks (in a folder that is missing: where it would be made), with 2 after a quiet
// minute. Says "Watches established." on stderr once nothing can slip past it.
var watchScript = 'IFS=:; pat=$1; set --; for b in "$HOME/.icons" "${XDG_DATA_HOME:-$HOME/.local/share}/icons" $(printf %s "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}" | sed "s|:|/icons:|g; s|\\$|/icons|"); do h="$b/hicolor"; [ -d "$h" ] || { [ -d "$b" ] || b=${b%/*}; [ -d "$b" ] && set -- "$@" "$b"; continue; }; for d in "$h" "$h"/*/ "$h"/*/apps/; do [ -d "$d" ] && set -- "$@" "$d"; done; done; for b in ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do [ -d "$b/pixmaps" ] && set -- "$@" "$b/pixmaps"; done; exec inotifywait -t 60 -e create -e moved_to -e close_write --include "$pat" "$@"';

// The paths watchScript waits for: a picture of one of these names, or a folder one can be in.
function watchFor(names) {
    const any = names.map(n => n.replace(/[.^$*+?()[\]{}|\\]/g, "\\$&")).join("|");
    return "/((" + any + ")\\.(png|svg)|\\.?icons|hicolor|scalable|[0-9]+x[0-9]+(@[0-9]+)?|apps)$";
}

// The largest file listScript's lines have for each of `names`, a pixmap only without another:
// { name: path }; a name with none is left out.
function found(lines, names) {
    const want = new Set(names), best = {}, out = {};
    for (const line of lines) {
        const m = /^([FP])\t(?:.*\/([^/]+)\/[^/]+|.*)\/([^/]+)\.(?:png|svg)$/.exec(line);
        if (!m || !want.has(m[3]))
            continue;
        const px = m[1] === "P" ? 1 : pixels(m[2]);
        if (px > (best[m[3]] ?? 0)) {
            best[m[3]] = px;
            out[m[3]] = line.slice(2);
        }
    }
    return out;
}

// A hicolor size folder in pixels: "128x128" 128, "256x256@2" 512, "scalable" any (Infinity),
// anything else 0.
function pixels(dir) {
    if (dir === "scalable")
        return Infinity;
    const m = /^(\d+)x\1(?:@(\d+))?$/.exec(dir);
    return m ? Number(m[1]) * Number(m[2] || 1) : 0;
}

// The lines of listScript -> { name: path } for each icon with a larger file than Qt can see.
function larger(lines) {
    let listed = null;
    const files = [];
    for (const line of lines) {
        const tab = line.indexOf("\t");
        if (tab < 0)
            continue;
        const kind = line.slice(0, tab), rest = line.slice(tab + 1);
        if (kind === "D" && listed === null)
            listed = rest.split(",").map(s => s.trim()).filter(s => s.length > 0);
        else if (kind === "F")
            files.push(rest);
    }
    const icons = {};
    for (const path of files) {
        const parts = path.split("/");
        if (parts.length < 4 || parts[parts.length - 2] !== "apps")
            continue;
        const dir = parts[parts.length - 3];
        const name = parts[parts.length - 1].replace(/\.(png|svg)$/, "");
        const px = pixels(dir);
        if (!name || px === 0)
            continue;
        const icon = icons[name] || (icons[name] = { seen: 0, best: 0, path: "" });
        if (dir.indexOf("@") < 0 && (listed === null || listed.indexOf(dir + "/apps") >= 0))
            icon.seen = Math.max(icon.seen, px);
        if (px > icon.best) {
            icon.best = px;
            icon.path = path;
        }
    }
    const out = {};
    for (const name in icons) {
        if (icons[name].best > icons[name].seen)
            out[name] = icons[name].path;
    }
    return out;
}
