.pragma library

// drift · Clipboard: what cliphist's list says about each entry, without touching the system.
// `cliphist list` prints "<id>\t<preview>"; binary entries read "[[ binary data 29 KiB png 329x200 ]]",
// text is cut to 100 characters with its whitespace folded.

var IMAGE_TYPES = { png: "image/png", jpeg: "image/jpeg", jpg: "image/jpeg", gif: "image/gif", webp: "image/webp", bmp: "image/bmp", avif: "image/avif", svg: "image/svg+xml", tiff: "image/tiff" };

var KINDS = ["all", "text", "image", "file", "link"];
var KIND_LABELS = { all: "All", text: "Text", image: "Images", file: "Files", link: "Links" };

// One list line -> { id, preview, kind, … } or null for a line that isn't an entry.
//   image: ext, mime, size ("29 KiB"), width, height
//   binary (not a picture): ext, size
//   file: paths (absolute, decoded), mime text/uri-list when a file manager copied them
//   link: url
//   colour: colour ("#1e66f5")
//   text: nothing more
function parseLine(line) {
    const tab = String(line).indexOf("\t");
    if (tab <= 0)
        return null;
    const id = line.slice(0, tab).trim();
    if (!/^\d+$/.test(id))
        return null;
    const preview = line.slice(tab + 1);
    const e = { id: id, preview: preview, kind: "text" };
    const bin = preview.match(/^\[\[ binary data (\d+(?:\.\d+)? \S+) (\S+)(?: (\d+)x(\d+))? \]\]$/);
    if (bin) {
        const ext = bin[2].toLowerCase();
        e.size = bin[1];
        e.ext = ext;
        if (IMAGE_TYPES[ext]) {
            e.kind = "image";
            e.mime = IMAGE_TYPES[ext];
            e.width = bin[3] ? Number(bin[3]) : 0;
            e.height = bin[4] ? Number(bin[4]) : 0;
        } else {
            e.kind = "binary";
        }
        return e;
    }
    const paths = filePaths(preview);
    if (paths.length > 0) {
        e.kind = "file";
        e.paths = paths;
        // A file manager's copy pastes as files again; a typed path stays text.
        if (/^((copy|cut)\s+)?file:\/\//.test(preview.trim()))
            e.mime = "text/uri-list";
        return e;
    }
    const t = preview.trim();
    if (/^https?:\/\/\S+$/i.test(t)) {
        e.kind = "link";
        e.url = t;
    } else if (/^#(?:[0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/i.test(t)) {
        e.kind = "colour";
        e.colour = t;
    }
    return e;
}

function parseList(text) {
    const out = [];
    for (const line of String(text || "").split("\n")) {
        const e = parseLine(line);
        if (e)
            out.push(e);
    }
    return out;
}

// Copied files: file managers put "file:///…" URIs on the clipboard (Nemo/Nautilus prefix them with
// "copy" or "cut"), one per line; cliphist's preview folds the lines into spaces. Plain absolute
// paths count only when the whole entry is one path. [] when it isn't a file list.
function filePaths(text) {
    let s = String(text || "").trim().replace(/^(copy|cut)\s+/, "");
    if (s.startsWith("file://")) {
        const parts = s.split(/\s+(?=file:\/\/)/);
        if (!parts.every(p => /^file:\/\/\/\S/.test(p)))
            return [];
        try {
            return parts.map(p => decodeURIComponent(p.replace(/^file:\/\//, "")));
        } catch (err) {
            return [];
        }
    }
    if (/^\/[^\s\n]+$/.test(s) && s.length > 1 && !s.endsWith("/"))
        return [s];
    return [];
}

// Filters "files" and "links" also take what looks like them; "text" is everything typed.
function matchesKind(e, kind) {
    if (!kind || kind === "all")
        return true;
    if (kind === "text")
        return e.kind === "text" || e.kind === "link" || e.kind === "colour";
    if (kind === "image")
        return e.kind === "image" || (e.kind === "file" && e.paths.some(p => mediaKind(p) === "image"));
    return e.kind === kind;
}

// Every word of the query somewhere in the preview (or a file name), any case.
function matchesQuery(e, query) {
    const words = String(query || "").toLowerCase().split(/\s+/).filter(w => w !== "");
    if (words.length === 0)
        return true;
    const hay = (e.preview + " " + (e.kind === "image" ? "image picture " + (e.ext || "") : "") + (e.paths ? " " + e.paths.join(" ") : "")).toLowerCase();
    return words.every(w => hay.includes(w));
}

function filter(entries, kind, query) {
    return (entries || []).filter(e => matchesKind(e, kind) && matchesQuery(e, query));
}

// What a file is, from its extension: image | video | audio | pdf | archive | folder | text.
function mediaKind(path) {
    const name = String(path).split("/").pop();
    const m = name.match(/\.([^./]+)$/);
    const ext = m ? m[1].toLowerCase() : "";
    if (["png", "jpg", "jpeg", "webp", "gif", "bmp", "svg", "avif", "heic", "tif", "tiff"].includes(ext))
        return "image";
    if (["mp4", "mkv", "webm", "mov", "avi", "m4v", "wmv"].includes(ext))
        return "video";
    if (["mp3", "flac", "ogg", "oga", "opus", "wav", "m4a", "aac"].includes(ext))
        return "audio";
    if (ext === "pdf")
        return "pdf";
    if (["zip", "rar", "7z", "tar", "gz", "xz", "zst", "bz2", "iso"].includes(ext))
        return "archive";
    if (ext === "")
        return "folder";
    return "text";
}

// The freedesktop icon name for a file kind.
function iconFor(kind) {
    return ({
            image: "image-x-generic",
            video: "video-x-generic",
            audio: "audio-x-generic",
            pdf: "application-pdf",
            archive: "package-x-generic",
            folder: "folder"
        })[kind] || "text-x-generic";
}

// The URI the thumbnail spec hashes (Nemo, Nautilus and Thunar escape like this).
function fileUri(path) {
    return "file://" + String(path).split("/").map(seg => encodeURIComponent(seg).replace(/[!'()*]/g, c => "%" + c.charCodeAt(0).toString(16).toUpperCase())).join("/");
}

// The row's title and the line under it.
function title(e) {
    switch (e.kind) {
    case "image":
        return "Image";
    case "binary":
        return (e.ext || "binary").toUpperCase() + " data";
    case "file":
        return e.paths.length === 1 ? e.paths[0].split("/").pop() : e.paths.length + " files";
    }
    return e.preview.trim() || "(blank)";
}
function subtitle(e, home) {
    const tilde = p => home && p.startsWith(home + "/") ? "~" + p.slice(home.length) : p;
    switch (e.kind) {
    case "image":
        return [String(e.ext).toUpperCase(), e.width ? e.width + " × " + e.height : "", e.size].filter(s => s).join("  ·  ");
    case "binary":
        return e.size;
    case "file":
        return e.paths.length === 1 ? tilde(e.paths[0].replace(/\/[^/]*$/, "") || "/") : e.paths.map(p => p.split("/").pop()).join(", ");
    case "link":
        return "Link";
    case "colour":
        return "Colour";
    }
    return "";
}

// Keeps a selection on the same entry when the list changes; else clamps it.
function keepSelection(entries, oldId, oldIndex) {
    const i = (entries || []).findIndex(e => e.id === oldId);
    if (i >= 0)
        return i;
    return Math.max(0, Math.min(oldIndex, (entries || []).length - 1));
}

// One list row's key: a pin is a copy of its own, so it never shares a row with its entry.
function rowKey(e) {
    return (e?.pinned ? "pin:" : "") + String(e?.id ?? "");
}
