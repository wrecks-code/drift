import QtQuick
import "../../kit/bar"
import "../../kit/qs"
import "../../kit/services"
import "../../kit/bar/clock.js" as Clock
import "../../kit/bar/dates.js" as Dates
import "../../kit/bar/units.js" as Units

// drift · Weather & Moon's weather view (content only): now, the next hours, the next days; above
// them why there is none or why it is old (no location, loading, a failed fetch).
// Host-free: the data as `weather` (WeatherMoon.qml), the host's look as `look`; `openRegion()` asks
// the host to open Region & Location.
PopoutColumn {
    id: popout

    property var look: ({})
    property WeatherMoon weather: null
    signal openRegion

    readonly property var now: Weather.weather
    readonly property bool f: Weather.useFahrenheit
    // None picked, or not found automatically (yet).
    readonly property bool noLocation: !Weather.coords
    // Every second hour from the next one on.
    readonly property var hours: (now.hourlyForecast || []).filter(h => new Date(h.rawTime) > weather.now).filter((h, i) => i % 2 === 0).slice(0, 6)
    // A forecast from before midnight still starts with yesterday.
    readonly property var days: (now.forecast || []).filter(d => d.rawDate >= Now.today).slice(0, 6)
    function dayName(i, d) {
        return i === 0 ? "Today" : Dates.text(d.rawDate + "T12:00", "weekday", popout.look);
    }
    // The widest day's name: the days' weather lines up after it.
    readonly property real dayWidth: Math.ceil(Math.max(0, ...days.map((d, i) => dayMetrics.advanceWidth(dayName(i, d)))))


    // Without a location: why, and a way to Region & Location.
    EmptyState {
        objectName: "weatherLocation"
        visible: popout.noLocation
        width: parent.width
        iconName: Weather.locating ? "my_location" : "location_off"
        text: Weather.noPlace ? "Pick a place to see its weather" : Weather.locating ? "Finding your location…" : Weather.locationError !== "" ? "No location: " + Weather.locationError : "No location yet"
        actionText: !Weather.locating ? "Region & Location" : ""
        onClicked: popout.openRegion()
    }

    EmptyState {
        visible: !popout.noLocation && !popout.now.available && Weather.lastError === ""
        width: parent.width
        iconName: Weather.busy ? "hourglass_empty" : "cloud_off"
        text: Weather.busy ? "Loading the weather…" : "No weather data yet"
    }

    // A failed fetch (with the age of the copy shown) or a copy older than two refreshes.
    SourceProblem {
        objectName: "weatherProblem"
        visible: !popout.noLocation && text !== ""
        look: popout.look
        what: "the weather"
        error: Weather.lastError
        fetched: Weather.fetchedAt
        oldAfter: 2 * Weather.refreshMs
        now: Weather.now
    }

    Row {
        visible: !!popout.now.available
        spacing: Sizes.spaceL

        WeatherIcon {
            width: 64 // size-exempt: the weather now, the popout's picture
            height: width
            kind: popout.weather.kind
            isDay: popout.weather.isDay
            litColor: Colours.text
            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Sizes.spaceXS

            // The temperature now, the one big number of the popout.
            PopoutText {
                role: "title"
                text: (popout.f ? popout.now.tempF : popout.now.temp) + "°"
                font.pixelSize: Sizes.textL
            }
            PopoutText {
                objectName: "weatherNow"
                role: "quiet"
                text: "\u2248 " + (popout.f ? popout.now.feelsLikeF : popout.now.feelsLike) + "°  \u00b7  " + Units.wind(popout.now.wind, ServiceSettings.windUnit, popout.f) + "  \u00b7  " + Units.percent(popout.now.humidity)
            }
        }
    }

    Row {
        id: hourRow
        visible: popout.hours.length > 0
        width: parent.width

        // Six fixed places: each shows the hour that falls there now, nothing comes or goes.
        Repeater {
            model: 6

            delegate: Column {
                id: hour
                required property int index
                // A place past the forecast keeps a blank hour, hidden.
                readonly property var modelData: popout.hours[index] ?? ({ rawTime: new Date(0), wCode: 0, isDay: true, temp: "", tempF: "" })
                visible: index < popout.hours.length
                width: hourRow.width / 6
                spacing: Sizes.spaceSM

                PopoutText {
                    role: "quiet"
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Clock.time(hour.modelData.rawTime, popout.look)
                }
                WeatherIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Sizes.iconL
                    height: width
                    kind: popout.weather.kindFor(hour.modelData.wCode)
                    isDay: hour.modelData.isDay
                    litColor: Colours.text
                }
                PopoutText {
                    role: "body"
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: (popout.f ? hour.modelData.tempF : hour.modelData.temp) + "°"
                }
            }
        }
    }

    Column {
        width: parent.width
        spacing: Sizes.spaceS

        // The days' text, measured (not shown).
        PopoutText {
            id: dayProbe
            role: "body"
            visible: false
        }
        FontMetrics {
            id: dayMetrics
            font: dayProbe.font
        }

        // Keyed by day: a new day fades in at the end, a past one out at the top.
        KeyedColumn {
            width: parent.width
            gap: Sizes.spaceS
            source: popout.days
            key: d => d.rawDate

            // The day, its weather and chance of rain after the widest day's name, the temperatures
            // at the end (PopoutValueRow).
            delegate: Component {
                PopoutValueRow {
                    id: day
                    required property var modelData
                    readonly property int index: popout.days.findIndex(d => d.rawDate === modelData.rawDate)
                    minHeight: Sizes.iconL
                    label: popout.dayName(index, modelData)
                    labelWidth: popout.dayWidth
                    value: (popout.f ? modelData.tempMinF : modelData.tempMin) + "° / " + (popout.f ? modelData.tempMaxF : modelData.tempMax) + "°"
                    detail: Component {
                        Row {
                            spacing: Sizes.spaceS

                            WeatherIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Sizes.iconL
                                height: width
                                kind: popout.weather.kindFor(day.modelData.wCode)
                                isDay: true
                                litColor: Colours.text
                            }
                            PopoutText {
                                role: "quiet"
                                anchors.verticalCenter: parent.verticalCenter
                                visible: (day.modelData.precipitationProbability ?? 0) > 0
                                text: Units.percent(day.modelData.precipitationProbability)
                            }
                        }
                    }
                }
            }
        }
    }
}
