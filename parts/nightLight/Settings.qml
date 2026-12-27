import QtQuick
import "../../kit"
import "../../kit/qs"
import "../../kit/services"
import "defaults.js" as D
import "../../kit/qs/fields.js" as Fields
import "../../kit/services/weather.js" as W

// Watched by drift-night-light (parts/nightLight/drift-night-light); changes apply without a restart.
// The location for the sun times is drift · Region & Location's.
DriftPage {
    id: page
    store: "driftNightLight"
    defaults: D.defaults

    function hm(text) {
        const m = String(text).match(/^(\d{1,2}):(\d{2})$/);
        return m ? [Number(m[1]), Number(m[2])] : [0, 0];
    }

    NightLight {
        id: light
    }
    // The automatic location (no place picked), while the page is open.
    ServiceRef {
        service: Weather
        active: !ServiceSettings.location
    }

    DriftCard {
        DriftSegmentsRow {
            width: parent ? parent.width : 0
            text: "Night light now"
            description: "Also in Quick Settings; the schedule is below"
            model: ["Off", "On", "Follow schedule"]
            values: ["off", "on", "schedule"]
            value: light.mode
            fallbackValue: "schedule"
            onEdited: v => light.setMode(v)
        }
        DriftSlider { page: page; key: "nightTemp"; description: "Lower = warmer, more orange. Daytime has no tint" }
    }

    DriftCard {
        title: "Schedule"
        DriftSegments {
            page: page
            key: "schedule"
            description: "Sun times for your location, or the same hours every day"
        }

        // The day as a bar: the night is a filled area that fades in over the fade time after
        // "starts" and fades out before "ends" (how wlsunset runs -s/-S/-d). With fixed times
        // the two handles drag in 15-minute steps; with the sun it shows today's times, read only.
        Item {
            id: day
            height: 118

            readonly property bool fixed: page.v("schedule") === "fixed" || !where
            // The location drift-night-light hands wlsunset (-l/-L): set by hand on Region &
            // Location, or found automatically; until one is known, the fixed times.
            readonly property var where: ServiceSettings.location ?? Weather.coords
            readonly property real lat: where ? where.lat : NaN
            readonly property real lon: where ? where.lon : NaN
            readonly property date now: Now.minute
            property int dragStart: -1
            property int dragEnd: -1
            property string dragging: ""

            readonly property int startMin: dragStart >= 0 ? dragStart : (fixed ? toMin(page.v("nightStart")) : sun.set)
            readonly property int endMin: dragEnd >= 0 ? dragEnd : (fixed ? toMin(page.v("nightEnd")) : sun.rise)
            readonly property int fadeMin: fixed ? page.v("fadeMinutes") : Math.max(1, sun.dusk - sun.set)
            // Sunset, sunrise and civil dusk in local minutes (kit/services/weather.js, as Weather &
            // Moon has them); in polar day or night the fixed defaults.
            readonly property var sun: {
                const s = W.sunTimes(now, lat, lon), dusk = W.sunTimes(now, lat, lon, -6).set;
                const min = d => d ? d.getHours() * 60 + d.getMinutes() : null;
                const set = min(s.set) ?? toMin(D.defaults.nightStart);
                return { set: set, rise: min(s.rise) ?? toMin(D.defaults.nightEnd), dusk: min(dusk) ?? set + D.defaults.fadeMinutes };
            }

            function toMin(t) {
                const hm = page.hm(t);
                return hm[0] * 60 + hm[1];
            }
            function label(m) {
                return Fields.hhmm(m);
            }
            function span(a, b) {
                return ((b - a) % 1440 + 1440) % 1440;
            }
            function intensity(t) {
                const len = span(startMin, endMin);
                const since = span(startMin, t);
                if (since >= len)
                    return 0;
                const f = Math.max(1, fadeMin);
                return Math.min(1, since / f, span(t, endMin) / f);
            }


            Rectangle {
                id: track
                x: 14
                y: 40
                width: parent.width - 28
                height: 34
                radius: Ui.radiusS
                color: Ui.surfaceContainerHighest

                Canvas {
                    id: fill
                    anchors.fill: parent
                    property var deps: [day.startMin, day.endMin, day.fadeMin, Ui.primary]
                    onDepsChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        ctx.save();
                        ctx.beginPath();
                        const r = track.radius;
                        ctx.moveTo(r, 0);
                        ctx.arcTo(width, 0, width, height, r);
                        ctx.arcTo(width, height, 0, height, r);
                        ctx.arcTo(0, height, 0, 0, r);
                        ctx.arcTo(0, 0, width, 0, r);
                        ctx.closePath();
                        ctx.clip();
                        ctx.fillStyle = Ui.primary;
                        for (let x = 0; x < width; x++) {
                            const a = day.intensity(x / width * 1440);
                            if (a <= 0)
                                continue;
                            ctx.globalAlpha = a * 0.9;
                            ctx.fillRect(x, 0, 1.5, height);
                        }
                        ctx.restore();
                    }
                }

                // Now
                Rectangle {
                    x: (day.now.getHours() * 60 + day.now.getMinutes()) / 1440 * track.width - 1
                    y: -5
                    width: 2
                    height: track.height + 10
                    radius: 1
                    color: Ui.surfaceText
                    opacity: Ui.quietLevel
                }

                Repeater {
                    model: [{ key: "start", label: "Night starts" }, { key: "end", label: "Night ends" }]
                    // A handle: dragged, or with the focus moved by the arrow keys, 15 minutes a step
                    // (Page Up and Down: an hour).
                    Item {
                        id: handle
                        required property var modelData
                        readonly property int minute: modelData.key === "start" ? day.startMin : day.endMin
                        x: minute / 1440 * track.width
                        height: track.height
                        objectName: "night:" + modelData.key
                        activeFocusOnTab: day.fixed
                        Accessible.role: Accessible.Slider
                        Accessible.name: modelData.label + " " + day.label(minute)

                        Keys.onPressed: event => {
                            const step = Fields.timeStep(event.key);
                            if (step === 0 || !day.fixed)
                                return;
                            const m = Math.round((minute + step) / 15) * 15;
                            page.set(modelData.key === "start" ? "nightStart" : "nightEnd", day.label(m));
                            event.accepted = true;
                        }

                        Rectangle {
                            visible: day.fixed
                            x: -width / 2
                            y: -Ui.spaceSM
                            width: Ui.spaceS
                            height: track.height + 2 * Ui.spaceSM
                            radius: Ui.pill(width)
                            color: Ui.surfaceText
                            border.width: Sizes.ringWidth
                            border.color: Ui.surfaceContainerHigh

                            FocusRing {
                                target: handle
                                radius: parent.radius
                            }
                        }
                        DriftLabel {
                            anchors.horizontalCenter: parent.left
                            y: -34
                            text: day.label(parent.minute)
                            font.pixelSize: Ui.textM
                            font.weight: Font.Medium
                            font.features: { "tnum": 1 }
                            color: Ui.surfaceText
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Ui.spaceM
                    enabled: day.fixed
                    hoverEnabled: true
                    cursorShape: day.fixed ? (pressed ? Qt.ClosedHandCursor : Qt.SizeHorCursor) : Qt.ArrowCursor
                    function minuteAt(px) {
                        const m = Math.round((px - 12) / track.width * 1440 / 15) * 15;
                        return ((m % 1440) + 1440) % 1440;
                    }
                    onPressed: mouse => {
                        const m = minuteAt(mouse.x);
                        const near = x => Math.min(day.span(m, x), day.span(x, m));
                        day.dragging = near(day.startMin) <= near(day.endMin) ? "start" : "end";
                        onPositionChanged(mouse);
                    }
                    onPositionChanged: mouse => {
                        if (!pressed || day.dragging === "")
                            return;
                        if (day.dragging === "start")
                            day.dragStart = minuteAt(mouse.x);
                        else
                            day.dragEnd = minuteAt(mouse.x);
                    }
                    onReleased: {
                        if (day.dragStart >= 0)
                            page.set("nightStart", day.label(day.dragStart));
                        if (day.dragEnd >= 0)
                            page.set("nightEnd", day.label(day.dragEnd));
                        day.dragStart = -1;
                        day.dragEnd = -1;
                        day.dragging = "";
                    }
                }
            }

            Repeater {
                model: [0, 3, 6, 9, 12, 15, 18, 21, 24]
                DriftLabel {
                    required property int modelData
                    x: track.x + modelData / 24 * track.width - width / 2
                    y: track.y + track.height + 8
                    text: modelData
                    font.pixelSize: Ui.textS
                    color: Ui.surfaceVariantText
                }
            }
        }
        DriftNote {
            visible: !day.fixed
            iconName: "wb_twilight"
            text: "Today at your location: sunset " + day.label(day.sun.set) + ", sunrise " + day.label(day.sun.rise) + ". The colour changes over the twilight after sunset and before sunrise."
        }
        DriftNote {
            visible: page.v("schedule") === "sun" && !day.where
            iconName: "location_off"
            text: Weather.noPlace ? "No place yet, so night follows the fixed times. Pick one in Settings → Region & Location." : "Your location is not known yet, so night follows the fixed times for now."
        }
        DriftNote {
            visible: day.fixed
            iconName: "swipe"
            text: "Drag a handle, or Tab to it and use the arrow keys. The soft edges are the fade: full night colour from " + day.label(day.startMin + day.fadeMin) + ", back to day colour at " + day.label(day.endMin) + "."
        }
        DriftSegments { visible: day.fixed; page: page; key: "fadeMinutes"; description: "How long the change from day to night colour takes" }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false
        DriftToggle { page: page; key: "skipHdr"; description: "Off: a monitor in HDR gets tinted too, which turns it red" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftRegion"; description: "The location the sun times are for" }
    }
}
