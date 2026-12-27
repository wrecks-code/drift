pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../qs"
import "../qs/agent.js" as Agent
import "weather.js" as W

// Current weather and forecast for the configured coordinates: MET Norway first, Open-Meteo if
// that fails. Polls every 30 min only while referenced; the last result is
// cached in ~/.cache/drift/weather.json so a restart shows it at once. `weather` has the shape
// weather.js gives it.
RefCounted {
    id: root

    // The location of drift · Region & Location (ServiceSettings.location); "lat,lon" here wins
    // (tests). With neither and "Find my location automatically" on, it is found from the internet
    // address, with the same lookup and the
    // same cache as drift-night-light (bin/drift_lib/location.py: ipinfo.io over https, the answer
    // in ~/.cache/drift/location.json and fresh for 6 h), so the two agree and look it up once.
    // Off, there is no place: nothing is looked up or downloaded, and no weather is kept.
    property string coordinates: ""
    readonly property var setCoords: W.parseCoords(coordinates) ?? ServiceSettings.location
    readonly property bool autoLocation: !setCoords && ServiceSettings.autoLocation
    property var autoCoords: null
    readonly property var coords: setCoords ?? (autoLocation ? autoCoords : null)
    readonly property bool noPlace: !setCoords && !autoLocation
    property string locateUrl: "https://ipinfo.io/json"
    property string locationPath: Paths.cache + "/location.json"
    readonly property real locationMaxAgeMs: 21600000
    // When the location in autoCoords was found (ms), 0 while none is known.
    property real locatedAt: 0
    // DRIFT_OFFLINE=1 (the tests' sandbox): nothing is looked up or downloaded.
    readonly property bool offline: Quickshell.env("DRIFT_OFFLINE") === "1"

    // `force`: look it up again now (the refresh in the popout), even while the last one is fresh.
    function locate(force) {
        if (!active || !autoLocation || locating || offline || (force !== true && Date.now() - locatedAt < locationMaxAgeMs))
            return;
        locating = true;
        const xhr = new XMLHttpRequest();
        const ask = request(() => {
            root.locating = false;
            root.locationError = "no answer from ipinfo.io";
            retry.interval = 120000;
            retry.restart();
        });
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || !answered(ask))
                return;
            root.locating = false;
            try {
                if (!xhr.responseText)
                    throw new Error("no connection to ipinfo.io");
                const j = JSON.parse(xhr.responseText);
                // {"loc": "52.5200,13.4050", …}; a private address gets {"bogon": true} and no loc.
                const c = W.parseCoords(j.loc);
                if (!c)
                    throw new Error(j.bogon ? "your internet address is a private one (a VPN?)" : (j.error?.message ?? "no coordinates"));
                root.autoCoords = c;
                root.locatedAt = Date.now();
                root.locationError = "";
                locationFile.write(JSON.stringify({ lat: c.lat, lon: c.lon, at: Math.floor(root.locatedAt / 1000) }) + "\n");
                cache.reload();
            } catch (e) {
                root.locationError = String(e.message ?? e);
                retry.interval = 120000;
                retry.restart();
            }
        };
        Agent.get(xhr, locateUrl);
        xhr.send();
    }
    property bool locating: false
    // Why the automatic location is not known ("" while it is, or while it is set by hand).
    property string locationError: ""

    // A request that does not answer within `timeoutMs` (a network that went away during suspend)
    // ends with `onTimeout`, so `busy` and `locating` never stay set and every later refresh still
    // runs. Each request gets a number; an answer after its time is dropped (`answered`).
    property int timeoutMs: 20000
    property int requests: 0
    property var timeouts: ({})
    function request(onTimeout) {
        const n = ++requests;
        const t = timeoutComp.createObject(root, { interval: timeoutMs });
        t.triggered.connect(() => {
            if (root.timeouts[n]) {
                delete root.timeouts[n];
                t.destroy();
                onTimeout();
            }
        });
        timeouts[n] = t;
        t.start();
        return n;
    }
    function answered(n) {
        const t = timeouts[n];
        if (!t)
            return false;
        delete timeouts[n];
        t.destroy();
        return true;
    }
    Component {
        id: timeoutComp
        Timer {}
    }

    // The shared cache: read when this service starts and whenever drift-night-light writes it.
    LiveFile {
        id: locationFile
        path: root.locationPath
        onRead: text => {
            try {
                const j = JSON.parse(text);
                const c = W.parseCoords(j.lat + "," + j.lon);
                if (c && j.at * 1000 > root.locatedAt) {
                    root.autoCoords = c;
                    root.locatedAt = j.at * 1000;
                }
            } catch (e) {}
            root.locate();
        }
        onGone: root.locate()
    }
    readonly property bool useFahrenheit: ServiceSettings.useFahrenheit

    property var weather: ({ available: false, loading: true })
    property real fetchedAt: 0
    property string lastError: ""
    property int failures: 0

    readonly property string cacheDir: Paths.cache
    property string cachePath: cacheDir + "/weather.json"
    property int refreshMs: 1800000
    property var providers: ["metno", "openmeteo"]
    // Tests point this at local files.
    property var urlFor: (provider, lat, lon) => provider === "metno" ? W.metNoUrl(lat, lon) : W.openMeteoUrl(lat, lon)

    // `force` (the refresh in the popout): the location is looked up again too.
    function refresh(force) {
        if (autoLocation)
            locate(force);
        if (!active || !coords || busy || offline)
            return;
        fetchFrom(0, coords);
    }
    // The copy in use is older than two refreshes (the network has been away, or every source failed).
    property real now: Date.now()
    readonly property bool stale: fetchedAt > 0 && now - fetchedAt > 2 * refreshMs

    property bool busy: false
    function fetchFrom(i, c) {
        if (i >= providers.length) {
            busy = false;
            failures++;
            retry.interval = Math.min(1800000, 120000 * Math.pow(2, failures - 1));
            retry.restart();
            return;
        }
        busy = true;
        const provider = providers[i];
        const xhr = new XMLHttpRequest();
        const ask = request(() => {
            root.lastError = provider + ": no answer";
            root.fetchFrom(i + 1, c);
        });
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || !answered(ask))
                return;
            try {
                if (xhr.status !== 200 && xhr.status !== 0)
                    throw new Error(provider + ": HTTP " + xhr.status);
                if (!xhr.responseText)
                    throw new Error(provider + ": no connection");
                const data = JSON.parse(xhr.responseText);
                const w = provider === "metno" ? W.fromMetNo(data, c.lat, c.lon, new Date()) : W.fromOpenMeteo(data);
                root.accept(w, c);
            } catch (e) {
                root.lastError = String(e.message ?? e);
                root.fetchFrom(i + 1, c);
            }
        };
        Agent.get(xhr, urlFor(provider, c.lat, c.lon));
        xhr.send();
    }
    function accept(w, c) {
        busy = false;
        if (noPlace)
            return;
        failures = 0;
        lastError = "";
        w.loading = false;
        weather = w;
        fetchedAt = Date.now();
        cache.setText(JSON.stringify({ fetched: fetchedAt, coords: c, weather: w }));
    }

    onActiveChanged: if (active) {
        mkdir.running = true;
        cache.reload();
    }
    // Switched on: look now, not on the next minute.
    onAutoLocationChanged: if (autoLocation)
        locate()
    // The place is gone and none is looked for: its weather goes too.
    onNoPlaceChanged: if (noPlace) {
        retry.stop();
        weather = { available: false, loading: false };
        fetchedAt = 0;
        lastError = "";
        locationError = "";
        failures = 0;
    }
    // The coordinates may arrive after the first try: read the cache for them, or fetch.
    onCoordsChanged: if (active) {
        if (fetchedAt > 0)
            refresh();
        else
            cache.reload();
    }

    FileView {
        id: cache
        path: root.cachePath
        printErrors: false
        onLoaded: {
            try {
                const j = JSON.parse(text());
                if (j.weather && root.coords && Math.abs(j.coords.lat - root.coords.lat) < 0.01 && Math.abs(j.coords.lon - root.coords.lon) < 0.01 && root.fetchedAt === 0) {
                    root.weather = j.weather;
                    root.fetchedAt = j.fetched;
                }
            } catch (e) {}
            root.refreshIfStale();
        }
        onLoadFailed: root.refreshIfStale()
    }
    Process {
        id: mkdir
        command: ["mkdir", "-p", root.cacheDir, root.locationPath.replace(/\/[^\/]*$/, "")]
    }

    // The minute timer and the cache's answer: never while a failed fetch waits for its retry, so
    // offline or with every source down the backoff (2 min, doubling up to 30) holds.
    readonly property bool backingOff: retry.running
    function refreshIfStale() {
        if (!backingOff && Date.now() - fetchedAt >= refreshMs)
            refresh();
    }

    Timer {
        interval: 60000
        running: root.active
        repeat: true
        onTriggered: {
            root.now = Date.now();
            root.refreshIfStale();
        }
    }
    Timer {
        id: retry
        onTriggered: root.refresh()
    }
}
