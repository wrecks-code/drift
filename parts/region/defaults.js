.pragma library

// drift · Region & Location: every setting and its default. Read by the settings page, the kit's
// services (kit/services/ServiceSettings.qml), drift-night-light and the tests; nowhere else may
// repeat a default. Without a latitude and longitude the place is found from the internet address when
// autoLocation is on; when it is off there is no place, and nothing asks for one.
var defaults = {
    autoLocation: false,
    latitude: "",
    longitude: "",
    elevation: "",
    // The place picked by name, with its coordinates (places.js stored).
    place: "",
    fahrenheit: false,
    windUnit: "temperature",
    holidays: "system",
    dateLanguage: "system",
    timeFormat: "HH:mm"
};
