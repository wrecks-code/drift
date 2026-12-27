import QtQuick
import "../../kit"
import "../../kit/qs"
import "../../kit/services"
import "defaults.js" as D
import "date.js" as Week
import "../../kit/bar/dates.js" as Dates

DriftPage {
    id: page
    store: "driftDate"
    defaults: D.defaults

    // Styles of kit/bar/dates.js: their shape follows Region & Location → Language of dates.
    readonly property var formats: ["short", "long", "dayLong", "dayYear", "weekdayNumeric", "numeric", "numericYear", "iso"]
    readonly property date now: Now.minute

    function sample(fmt) {
        return Dates.text(now, fmt, Ui.barLook);
    }


    DriftCard {
        title: "Look"

        // Formats by name are a dropdown, each entry today's date in it.
        DriftSelect {
            page: page
            key: "format"
            options: page.formats.map(f => ({ label: page.sample(f), value: f })).concat([{ label: "Your own", value: "custom" }])
        }

        DriftText {
            page: page
            key: "customFormat"
            visible: page.v("format") === "custom"
            description: "d day, ddd weekday, M month, yyyy year; anything else as it is"
            placeholderText: Dates.pattern("short", Ui.barLook)
        }
        DriftToggle { page: page; key: "showWeek"; description: "Adds \"· W" + Week.isoWeek(page.now) + "\" (ISO week) after the date" }
        DriftToggle { page: page; key: "muted"; description: "Greyer than the time, so the time stands out" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftRegion"; description: "The language of dates and the public holidays marked in the month" }
        DriftLink { to: "driftTime" }
    }
}
