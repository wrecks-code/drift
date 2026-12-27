import QtQuick
import "../../kit"
import "../../kit/qs"
import "../networkTraffic"
import "defaults.js" as D

DriftPage {
    id: page
    store: "driftNetworkTraffic"
    defaults: D.defaults

    // Thresholds are stored in Mbit/s; the presets are round numbers in MB/s.
    readonly property bool inBytes: v("unit") === "MB"
    function rate(mbit) {
        return inBytes ? String(mbit / 8) + " MB/s" : String(mbit) + " Mbit/s";
    }
    function presets(mbits) {
        return mbits.map(m => ({ label: rate(m), value: m }));
    }

    DriftCard {
        title: "Look"

        DriftTiles {
            page: page
            stageColor: Ui.surfaceContainer
            key: "arrowStyle"
            columns: 3
            previewHeight: 44
            preview: Component {
                Row {
                    spacing: Ui.spaceM
                    Repeater {
                        model: ["down", "up"]
                        NetArrow {
                            required property string modelData
                            direction: modelData
                            variant: parent.parent.option.value
                            width: 20
                            height: 20
                        }
                    }
                }
            }
        }

        DriftSegments {
            page: page
            key: "style"
            description: "Both: the quiet one is dimmed"
        }

        DriftSegments {
            page: page
            key: "unit"
        }
        DriftToggle { page: page; key: "showUnit" }
        DriftToggle {
            page: page
            key: "showTopApp"
            description: "The app with the most traffic, next to the rate while it shows"
        }
    }

    DriftCard {
        title: "Thresholds"
        description: "After 8 s in a row above the line, so short bursts stay out"

        DriftSelect {
            page: page
            key: "downThreshold"
            options: page.presets([8, 16, 40, 80, 200])
        }
        DriftSelect {
            page: page
            key: "upThreshold"
            description: "Replies a download sends back don't count"
            options: page.presets([2, 4, 8, 16, 40])
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftPerformanceMonitor" }
        DriftLink { to: "driftWifi" }
    }
}
