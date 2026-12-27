.pragma library

// The launcher's web search: the engine a plain query goes to, from Settings → Launcher
// (`webEngine`: one of ENGINES' ids or "custom"; `webEngineUrl`: the own address, `%s` where the
// query goes). The short keys ("yt cats", "gh drift") stay in Search.qml.

var ENGINES = [
    { id: "duckduckgo", name: "DuckDuckGo", url: "https://duckduckgo.com/?q=%s", icon: "duckduckgo" },
    { id: "google", name: "Google", url: "https://www.google.com/search?q=%s", icon: "google" },
    { id: "startpage", name: "Startpage", url: "https://www.startpage.com/do/search?query=%s", icon: "web-browser" }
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

// The address that searches `term`: at %s, or appended when the address has none.
function searchUrl(url, term) {
    var q = encodeURIComponent(term);
    return url.indexOf("%s") >= 0 ? url.split("%s").join(q) : url + q;
}
