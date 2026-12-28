import QtQuick
import "../../kit"
import "../../kit/qs"
import "../../kit/services"
import "defaults.js" as D
import "holidays.js" as Hol
import "dates.js" as Dates
import "../../kit/qs/declared.js" as Declared
import "../../kit/bar/clock.js" as Clock
import "../../kit/bar/dates.js" as DateText

// drift · Region & Location: the one location of the weather, the moon and ISS times and the
// night light's sunset, the units of temperature and wind, the language of dates, the time format
// and the public holidays. Read through kit/services/ServiceSettings.qml and by drift-night-light. A
// place wins; without one it is found from the internet address, if that is switched on.
DriftPage {
    id: page
    store: "driftRegion"
    defaults: D.defaults

    readonly property date now: Now.minute
    // The lock screen writes the time and the date as picked here (lock-text.conf, parts/idle/apply.py);
    // hyprlock reads it on its next start.
    readonly property DriftApply applier: DriftApply { page: page }
    // The country or part of one the calendar marks, "system" resolved.
    readonly property string holidays: Hol.resolve(v("holidays"), Qt.locale().name)
    readonly property alias placeRows: place

    DriftCard {
        title: "Where you are"
        description: "Weather, moon, ISS times and the night light's sunset use it"

        DriftToggleRow {
            objectName: "autoLocation"
            width: parent ? parent.width : 0
            text: Parts.declared(page.store, "autoLocation").label ?? ""
            description: "Asks ipinfo.io where your internet address is"
            checked: place.automatic
            resets: page.resets
            resetKeys: ["autoLocation", "latitude", "longitude", "elevation", "place"]
            onEdited: on => place.setAutomatic(on)
        }
        PlaceRows {
            id: place
            page: page
        }
    }

    DriftCard {
        title: "Units"
        DriftSegments {
            page: page
            key: "fahrenheit"
            text: "Temperature"
            options: [{ label: "°C", value: false }, { label: "°F", value: true }]
        }
        DriftSelect {
            page: page
            key: "windUnit"
            description: "Like the temperature: km/h with °C, mph with °F"
        }
    }

    DriftCard {
        title: "Dates"
        description: "For every date and time Drift shows"

        DriftSegments {
            page: page
            key: "dateLanguage"
            text: "Language of dates"
            description: "Weekday and month names. Today: " + DateText.text(page.now, "long", { locale: Dates.locale(page.stored) })
            options: [{ label: "System", value: "system" }, { label: "English", value: "english" }]
        }
        DriftSelect {
            page: page
            key: "timeFormat"
            text: "Time format"
            description: "Every time Drift shows"
            options: Clock.CHOICES.map(c => ({ label: c.label + "  ·  " + Clock.time(page.now, { timeFormat: c.value, locale: Dates.locale(page.stored) }), value: c.value }))
        }
        // One setting in two rows: the country, then the part of it.
        DriftSelectRow {
            objectName: "holidayCountry"
            readonly property string key: "holidays"
            width: parent ? parent.width : 0
            text: "Public holidays"
            description: Hol.about(page.v("holidays"), Qt.locale().name)
            options: Hol.choices.filter(c => Hol.countryOf(c.value) === c.value)
            value: Hol.countryOf(page.v("holidays"))
            fallbackValue: page.defaults.holidays
            note: Hol.known(page.v("holidays")) ? "" : Declared.unknownNote(["off"], page.v("holidays"))
            resets: page.resets
            resetKeys: ["holidays"]
            onEdited: v => {
                if (v !== value)
                    page.set("holidays", v);
            }
        }
        DriftSelectRow {
            objectName: "holidayRegion"
            width: parent ? parent.width : 0
            visible: options.length > 0
            text: "Region"
            description: "Some holidays are only in a part of the country"
            options: Hol.regionsOf(page.holidays)
            value: page.holidays
            onEdited: v => page.set("holidays", v)
        }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false
        description: "The exact point, instead of a place's"

        DriftNumberRow { minimum: -90; maximum: 90; decimals: 6; page: page; key: "latitude"; text: "Latitude"; description: "Degrees, north positive"; placeholderText: "52.5200" }
        DriftNumberRow { minimum: -180; maximum: 180; decimals: 6; page: page; key: "longitude"; text: "Longitude"; description: "Degrees, east positive"; placeholderText: "13.4050" }
        DriftNumberRow { minimum: -500; maximum: 9000; decimals: 1; page: page; key: "elevation"; text: "Elevation"; description: "Metres above sea level, for slightly more exact rise times"; placeholderText: "0" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftCalendar" }
        DriftLink { to: "driftDate" }
        DriftLink { to: "driftTime" }
        DriftLink { to: "driftNextMeeting" }
        DriftLink { to: "driftNightLight" }
        DriftLink { to: "driftWeatherMoon" }
    }
}
