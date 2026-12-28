.pragma library

// The launcher's web search: the engine a plain query goes to, from Settings → Launcher
// (`webEngine`: one of ENGINES' ids or "custom"; `webEngineUrl`: the own address, `%s` where the
// query goes), and the short keys in front of one ("yt cats", "gh drift"): KEYS and the user's own
// (`webKeys`: [{ key, name, url }]). Used by surfaces/launcher/Search.qml and the settings page.

var ENGINES = [
    { id: "duckduckgo", name: "DuckDuckGo", url: "https://duckduckgo.com/?q=%s", icon: "duckduckgo" },
    { id: "google", name: "Google", url: "https://www.google.com/search?q=%s", icon: "google" },
    { id: "startpage", name: "Startpage", url: "https://www.startpage.com/do/search?query=%s", icon: "web-browser" }
];

var KEYS = [
    { key: "g", name: "Google", url: "https://www.google.com/search?q=%s", icon: "google" },
    { key: "yt", name: "YouTube", url: "https://www.youtube.com/results?search_query=%s", icon: "youtube" },
    { key: "w", name: "Wikipedia", url: "https://en.wikipedia.org/w/index.php?search=%s", icon: "wikipedia" },
    { key: "aur", name: "AUR", url: "https://aur.archlinux.org/packages?K=%s", icon: "distributor-logo-archlinux" },
    { key: "aw", name: "ArchWiki", url: "https://wiki.archlinux.org/index.php?search=%s", icon: "distributor-logo-archlinux" },
    { key: "gh", name: "GitHub", url: "https://github.com/search?q=%s", icon: "github" },
    { key: "pdb", name: "ProtonDB", url: "https://www.protondb.com/search?q=%s", icon: "steam" }
];

// An own address is used when it is http(s) and marks the query's place with %s.
function validUrl(url) {
    return typeof url === "string" && /^https?:\/\/[^\s/]+/.test(url.trim()) && url.indexOf("%s") >= 0;
}

// The host of an address, for "Search <host> for …".
function host(url) {
    var m = /^https?:\/\/(?:www\.)?([^\/?#:]+)/.exec(String(url).trim());
    return m ? m[1] : "the web";
}

// The engine for the settings: { name, url, icon }. An unknown id or an unusable own address is Google.
function engine(choice, customUrl) {
    if (choice === "custom" && validUrl(customUrl))
        return { name: host(customUrl), url: customUrl.trim(), icon: "web-browser" };
    for (var i = 0; i < ENGINES.length; i++)
        if (ENGINES[i].id === choice)
            return ENGINES[i];
    return ENGINES[1];
}

// The address that searches `term`.
function searchUrl(url, term) {
    return url.split("%s").join(encodeURIComponent(term));
}

// What is wrong with an address typed on the page, "" when nothing is.
function urlProblem(url) {
    var t = String(url || "").trim();
    if (t === "" || validUrl(t))
        return "";
    return t.indexOf("%s") < 0 ? "Needs %s" : "Needs to start with https:// or http://";
}

// What is wrong with a key typed on the page: one word that is not the start of an emoji search or
// a sum, and not taken by another entry of `own`.
function keyProblem(key, own) {
    var k = String(key || "").trim().toLowerCase();
    if (/\s/.test(k))
        return "One word, without spaces";
    if (/^[:=]/.test(k))
        return "Can't start with : or =";
    return own.some(function (e) { return e && e.key === k; }) ? "You already have this key" : "";
}

// The entry as it is stored; null while a field is empty or wrong.
function entry(key, name, url, own) {
    var k = String(key || "").trim().toLowerCase(), u = String(url || "").trim();
    if (k === "" || keyProblem(k, own) !== "" || !validUrl(u))
        return null;
    return { key: k, name: String(name || "").trim() || host(u), url: u };
}

// The site a short key searches: the user's own first, then KEYS; null for no key.
function byKey(key, own) {
    var mine = own.find(function (e) { return e && e.key === key && validUrl(e.url); });
    if (mine)
        return { name: mine.name || host(mine.url), url: mine.url, icon: "web-browser" };
    return KEYS.find(function (e) { return e.key === key; }) || null;
}
