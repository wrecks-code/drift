.pragma library

// The language of weekday and month names (Region & Location → "Language of dates"): the
// system's, or English whatever the system says. kit/qs/DriftSettings.qml reads it through the
// link kit/qs/region-dates.js (parts/style/part.json "links") as `dateLocale`.
function locale(region) {
    return region && region.dateLanguage === "english" ? Qt.locale("en_GB") : Qt.locale();
}
