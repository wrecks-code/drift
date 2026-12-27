import QtQuick
import "../../kit"
import "../../kit/services"
import "places.js" as Places

// The place itself, under the switch "Find my location automatically": what the lookup found or why
// it could not, the place picked, and the search for one by name. On Region & Location and on the
// welcome page (surfaces/settings/Welcome.qml). `page`: a DriftPage on the store driftRegion.
Column {
    id: rows

    // One entry of the card that holds it; its rows leave the background to the card.
    readonly property bool isSettingsRow: true
    readonly property bool isSettingsGroupHost: true
    required property DriftPage page

    readonly property bool setByHand: ServiceSettings.location !== null
    readonly property bool automatic: page.v("autoLocation") && !setByHand
    // The place picked by name, as long as its coordinates are the ones in use (Advanced may have
    // others typed over them).
    readonly property string placeName: Places.nameAt(page.v("place"), page.v("latitude"), page.v("longitude"))
    readonly property PlaceSearch search: PlaceSearch {
        query: find.text
    }

    // On: a place picked goes. Off: there is none until one is picked.
    function setAutomatic(on) {
        page.setMany(on ? { autoLocation: true, latitude: "", longitude: "", elevation: "", place: "" } : { autoLocation: false });
    }
    function pick(p) {
        page.setMany({ autoLocation: false, latitude: p.latitude, longitude: p.longitude, elevation: p.elevation, place: Places.stored(p) });
        find.text = "";
    }
    function coords(lat, lon) {
        return Number(lat).toFixed(2) + ", " + Number(lon).toFixed(2);
    }

    width: parent?.width ?? 0
    visible: !automatic || note.wanted

    // The automatic location, while the page is open.
    ServiceRef {
        service: Weather
        active: rows.automatic
    }

    DriftNote {
        id: note
        readonly property bool wanted: rows.automatic && (Weather.autoCoords !== null || Weather.locationError !== "")
        visible: wanted
        iconName: Weather.autoCoords ? "my_location" : "location_off"
        text: Weather.autoCoords ? "Found: near " + rows.coords(Weather.autoCoords.lat, Weather.autoCoords.lon) + ". A VPN can move it far away; then switch this off and pick a place." : "Couldn't find it from your internet address: " + Weather.locationError + ". Switch this off and pick a place."
    }
    DriftRow {
        objectName: "place"
        visible: rows.setByHand
        iconName: "location_on"
        text: rows.placeName !== "" ? rows.placeName : "Near " + rows.coords(rows.page.v("latitude"), rows.page.v("longitude"))
    }
    DriftRow {
        visible: !rows.automatic
        text: rows.setByHand ? "Another place" : "Find a place"
        description: rows.setByHand ? "" : "Without one: no weather, and fixed times for the night light"
        below: DriftField {
            id: find
            objectName: "placeField"
            width: parent ? parent.width : 0
            iconName: "search"
            placeholderText: "Town or city"
            onAccepted: {
                if (rows.search.matches.length > 0)
                    rows.pick(rows.search.matches[0]);
            }
        }
    }
    // model-exempt: the whole list is another one with each answer; no row stays or moves
    Repeater {
        model: rows.search.matches

        delegate: DriftRow {
            required property var modelData
            clickable: true
            iconName: "add_location"
            text: modelData.name
            description: modelData.detail
            onClicked: rows.pick(modelData)
        }
    }
    DriftEmpty {
        visible: !rows.automatic && rows.search.message !== ""
        iconName: "location_off"
        text: rows.search.message
    }
}
