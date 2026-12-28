import QtQuick
import Quickshell
import "kit/qs"
import "kit/qs/settings.js" as DS
import "kit/qs/look.js" as L
import "kit/services"
import "kit/services/weather.js" as W
import "parts/weatherMoon"
import "parts/weatherMoon/defaults.js" as SkyD

// Headless test: Weather & Moon without a place (Region & Location: none picked, "Find my location
// automatically" off, as on a new install) asks nobody. Every address goes to the test's own server
// (DRIFT_TEST_SERVER), which notes what it is asked and by whom: the mark this shell sends at the
// end of the first half must be the first request it sees (run_barhost checks its list). Then the
// lookup is switched on, so the same wiring is seen to ask.
ShellRoot {
    TestRun {
        id: run
    }
    Item {
        id: t

        readonly property string server: Quickshell.env("DRIFT_TEST_SERVER")
        readonly property var look: Object.assign({}, L.defaults, { timeFormat: "HH:mm", locale: Qt.locale("en_GB") })
        property bool marked: false

        WeatherMoon {
            id: data
            conf: DS.read({}, SkyD.defaults)
            look: t.look
        }
        WeatherPill {
            id: pill
            conf: data.conf
            look: t.look
            weather: data
        }
        Popout {
            id: popout
            width: 360
            look: t.look
            weather: data
        }
        // The popout's wind, from the stand-in forecast's 3 m/s.
        function wind(item) {
            if (item.objectName === "weatherNow")
                return item.text.split("\u00b7")[1].trim();
            return Array.from(item.children).map(wind).find(w => w) ?? "";
        }
        function empty() {
            return popout.children.filter(c => c.objectName === "weatherLocation")[0];
        }

        Component.onCompleted: {
            Weather.locateUrl = server + "/lookup";
            Weather.urlFor = provider => server + "/" + provider;
            IssOrbit.url = server + "/iss";
            run.steps([
                [() => DriftSettings.ready && Weather.active, () => {
                    // What the popout's refresh and the minute timer do.
                    Weather.refresh(true);
                    Weather.refreshIfStale();
                    run.check("no place: nothing asked, nothing waits for an answer", Weather.noPlace && Weather.requests === 0 && !Weather.busy && !Weather.locating && !IssOrbit.active, [Weather.noPlace, Weather.requests, IssOrbit.active]);
                    run.check("no place: the popout asks for one, with a way there and no error", t.empty().visible && t.empty().text === "Pick a place to see its weather" && t.empty().actionText === "Region & Location" && Weather.lastError === "" && Weather.locationError === "", t.empty().text);
                    run.check("no place: the pill is its quiet icon, without a number", pill.implicitWidth > 0 && !data.available && !data.current, [pill.implicitWidth, data.available]);
                    const xhr = new XMLHttpRequest();
                    xhr.onreadystatechange = () => {
                        if (xhr.readyState === XMLHttpRequest.DONE)
                            t.marked = true;
                    };
                    xhr.open("GET", t.server + "/mark");
                    xhr.send();
                }],
                [() => t.marked, () => DriftSettings.set("driftRegion", "autoLocation", true)],
                [() => data.available && IssOrbit.triedAt > 0, () => {
                    run.check("switched on: the lookup's place, its weather and the ISS", Weather.coords?.lat === 12.5 && data.available && IssOrbit.active, [JSON.stringify(Weather.coords), data.available]);
                    const winds = [t.wind(popout)];
                    for (const [key, value] of [["fahrenheit", true], ["windUnit", "kmh"], ["windUnit", "ms"], ["fahrenheit", false], ["windUnit", "mph"]]) {
                        DriftSettings.set("driftRegion", key, value);
                        winds.push(t.wind(popout));
                    }
                    run.check("the popout's wind: like the temperature without a unit picked, else the one picked", winds.join() === "11 km/h,7 mph,11 km/h,3 m/s,3 m/s,7 mph", winds.join());
                    DriftSettings.set("driftRegion", "autoLocation", false);
                }],
                [() => Weather.noPlace && !data.available, () => {
                    run.check("switched off again: the place and its weather are gone", Weather.coords === null && !data.available && data.sky === null && t.empty().visible, JSON.stringify(Weather.coords));
                }],
            ]);
        }
    }
}
