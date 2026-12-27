import QtQuick
import "../../kit/services"
import "../../kit/services/sky.js" as Sky
import "tonight.js" as T

// drift · Weather & Moon's data: the weather from the Weather service, the moon and tonight's sky
// (sky.js) for the same place (drift · Region & Location), ISS passes from IssOrbit. Shared
// by the pill and the sky popout; it holds the services while the widget is in the bar.
Item {
    id: root

    // DS.read(<stored settings>, defaults.js), done by the host.
    property var conf: ({})
    // The host's look: tonight's times are in its time format.
    property var look: ({})

    readonly property bool issEnabled: conf.issEnabled
    readonly property real elevation: ServiceSettings.elevation
    // The ISS icon shows this long before a visible pass.
    readonly property int issLeadMinutes: 15

    // The weather's location: the place picked on Region & Location, or found automatically; null without one.
    readonly property var coords: Weather.coords

    property var now: Now.minute
    readonly property var quick: Sky.quickMoon(now)
    readonly property var tle: IssOrbit.tle
    // The sky, worked out again on the minute (kit/services/Now.qml) and when the place or the ISS orbit changes.
    readonly property var sky: coords ? Sky.compute(coords.lat, coords.lon, elevation, now, issEnabled ? tle : null) : null

    readonly property var upcomingIss: {
        if (!sky || !sky.iss)
            return [];
        const t = now.getTime();
        return sky.iss.filter(p => p.end.getTime() > t);
    }
    readonly property bool issSoon: issEnabled && upcomingIss.length > 0 && upcomingIss[0].start.getTime() - now.getTime() < issLeadMinutes * 60000

    // Only what can be seen from here tonight with the naked eye (tonight.js).
    readonly property var skyTonight: T.skyTonight(sky, upcomingIss, now, Weather.weather.hourlyForecast || [], look)

    readonly property int code: Weather.weather.wCode ?? -1
    readonly property bool isDay: Weather.weather.isDay ?? true
    readonly property string kind: kindFor(code)
    function kindFor(code) {
        if ([0, 1].includes(code))
            return "clear";
        if (code === 2)
            return "partly";
        if (code === 3)
            return "cloud";
        if ([45, 48].includes(code))
            return "fog";
        if ([71, 73, 75, 77, 85, 86].includes(code))
            return "snow";
        if ([95, 96, 99].includes(code))
            return "thunder";
        if (code >= 51 && code <= 82)
            return "rain";
        return "cloud";
    }

    // The Material symbol for a weather kind (the pill's icon in the Material family).
    function materialName(kind, day) {
        switch (kind) {
        case "clear":
            return day ? "sunny" : "bedtime";
        case "partly":
            return day ? "partly_cloudy_day" : "partly_cloudy_night";
        case "rain":
            return "rainy";
        case "snow":
            return "weather_snowy";
        case "fog":
            return "foggy";
        case "thunder":
            return "thunderstorm";
        }
        return "cloud";
    }

    // The moon takes the weather icon's place only when it can actually be seen.
    readonly property bool showMoon: conf.moonReplacesWeather && !isDay && kind === "clear" && (sky?.moon?.altitude ?? -1) > 0

    // Weather to show: there, and not older than two refreshes. Without it the pill is quiet and
    // shows no number; the popout says why.
    readonly property bool available: !!Weather.weather.available
    readonly property bool current: available && !Weather.stale

    readonly property string tempText: {
        const w = Weather.weather;
        if (!w.available)
            return "--";
        const f = Weather.useFahrenheit;
        const value = conf.tempMode === "feels" ? (f ? w.feelsLikeF : w.feelsLike) : (f ? w.tempF : w.temp);
        return Math.round(value) + (conf.shortUnit ? "°" : (f ? "°F" : "°C"));
    }

    ServiceRef {
        service: Weather
        active: true
    }
    ServiceRef {
        service: IssOrbit
        active: root.issEnabled && !Weather.noPlace
    }
}
