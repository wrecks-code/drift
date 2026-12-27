import QtQuick
import "../../kit"
import "../../kit/services"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftWeatherMoon"
    defaults: D.defaults

    DriftCard {
        title: "Temperature"
        DriftSegments {
            page: page
            key: "tempMode"
        }
        DriftSegments {
            page: page
            key: "shortUnit"
            visible: page.v("tempMode") !== "hide"
            options: [{ label: "4 " + (Weather.useFahrenheit ? "°F" : "°C"), value: false }, { label: "4°", value: true }]
        }
    }

    DriftCard {
        title: "Moon"
        DriftToggle { page: page; key: "moonReplacesWeather"; description: "On clear nights while the moon is up; the popout opens on the sky" }
        DriftToggle { page: page; key: "moonPercent"; visible: page.v("moonReplacesWeather") }
    }

    DriftCard {
        title: "Space station"
        DriftToggle { page: page; key: "issEnabled"; description: "From 15 minutes before the station crosses your sky after dark" }
    }

    DriftCard {
        title: "Sources"
        DriftNote { text: "Weather data from MET Norway and Open-Meteo (CC BY 4.0), the space station's orbit from CelesTrak" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftRegion"; description: "Where the weather, moon and ISS times are for, and °C or °F" }
    }
}
