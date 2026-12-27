import QtQuick
import "../../kit/qs"
import "../../kit/services"
import "../../kit/motion"
import "date.js" as Dt
import "../region/holidays.js" as Hol
import "calendar.js" as Cal
import "../../kit/bar/dates.js" as Dates

// The Date popout: today written out, then a month with ISO week numbers, today as a filled circle
// with bold digits, holidays with a bar under the number, the days of the neighbouring months
// faint. A click on a day rings it and says below how far away it is; without one the next holiday
// is there. The arrows or the wheel go through the months, a click on the month's name picks a month, one
// on the year a year. Weekday and month names follow the bar's locale, as the Date pill does.
PopoutColumn {
    id: popout

    // The holidays shown (holidays.js), "off" for none.
    property string region: "off"
    // The bar's look (kit/qs/look.js), handed in by the widget.
    property var look: ({})
    readonly property var locale: look.locale ?? Qt.locale()
    readonly property var firstDay: locale.firstDayOfWeek

    readonly property date today: Now.minute

    property int year: today.getFullYear()
    property int month: today.getMonth()
    readonly property bool atToday: year === today.getFullYear() && month === today.getMonth()
    readonly property var weeks: Cal.weeks(year, month, firstDay)
    // "days", "months" or "years".
    property string view: "days"
    // The clicked day, null for none.
    property var picked: null
    readonly property var nextHoliday: picked ? null : Hol.next(today, region)
    readonly property var noted: picked ?? nextHoliday?.date ?? null

    function go(by) {
        if (view === "days") {
            const t = Cal.shift(year, month, by);
            year = t.year;
            month = t.month;
        } else {
            year += view === "months" ? by : by * 12;
        }
    }

    function pick(date) {
        picked = picked && Cal.sameDay(picked, date) ? null : date;
        year = date.getFullYear();
        month = date.getMonth();
    }

    function format(date, style) {
        return Dates.text(date, style, look);
    }

    // size-exempt: the week numbers' column
    readonly property real weekCol: 30
    readonly property real cell: (width - weekCol) / 7


    Column {
        width: popout.width
        spacing: Sizes.spaceXXS

        // Today is the popout's headline, a size above the text in it.
        PopoutText {
            role: "title"
            text: popout.format(popout.today, "long")
            font.pixelSize: Sizes.textXL
        }
        PopoutText {
            role: "quiet"
            text: "Week " + Dt.isoWeek(popout.today) + "  ·  " + Cal.yearLeft(popout.today)
        }
    }

    PopoutDivider {
        width: popout.width
    }

    // What is shown (a click picks a month, then a year), the way back to today, and the arrows.
    Item {
        width: popout.width
        height: Sizes.buttonM

        PillButton {
            anchors.verticalCenter: parent.verticalCenter
            textSize: Sizes.textS
            on: popout.view !== "days"
            text: {
                if (popout.view === "days")
                    return popout.format(new Date(popout.year, popout.month, 1, 12), "month");
                if (popout.view === "months")
                    return String(popout.year);
                const y = Cal.years(popout.year);
                return y[0] + " – " + y[11];
            }
            iconName: popout.view === "years" ? "expand_less" : "expand_more"
            iconAfter: true
            onClicked: popout.view = popout.view === "days" ? "months" : popout.view === "months" ? "years" : "days"
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Sizes.spaceSM

            PillButton {
                visible: !popout.atToday || popout.view !== "days" || popout.picked !== null
                text: "Today"
                onClicked: {
                    popout.view = "days";
                    popout.picked = null;
                    popout.year = popout.today.getFullYear();
                    popout.month = popout.today.getMonth();
                }
            }
            PillButton {
                width: height
                iconName: "chevron_left"
                Accessible.name: "Previous"
                onClicked: popout.go(-1)
            }
            PillButton {
                width: height
                iconName: "chevron_right"
                Accessible.name: "Next"
                onClicked: popout.go(1)
            }
        }
    }

    // The days, or the picker in the same room: the view shown fades out and the next one in, in
    // Drift's motion; the room keeps the days' height, so nothing below moves.
    property string shownView: "days"
    Appear {
        id: viewMotion
        shown: popout.shownView === popout.view
        cfg: DriftSettings.motion
        // After this change has settled, not inside it (a binding loop on `present` else).
        onPresentChanged: if (!present)
            Qt.callLater(() => popout.shownView = popout.view)
    }
    Item {
        width: popout.width
        height: days.height
        opacity: viewMotion.o
        scale: viewMotion.s

        Column {
            id: days
            width: popout.width
            spacing: popout.spacing
            visible: popout.shownView === "days"

            // Weekday names, starting where the locale's week starts.
            Row {
                x: popout.weekCol

                Repeater {
                    model: 7

                    delegate: PopoutText {
                        required property int index
                        role: "quiet"
                        width: popout.cell
                        horizontalAlignment: Text.AlignHCenter
                        text: popout.locale.dayName((popout.firstDay + index) % 7, Locale.ShortFormat)
                    }
                }
            }

            Column {
                width: popout.width

                // model-exempt: the weeks of the shown month: the whole grid is new when the month changes
                Repeater {
                    model: popout.weeks

                    delegate: Row {
                        id: week
                        required property var modelData

                        PopoutText {
                            role: "quiet"
                            width: popout.weekCol
                            height: Sizes.controlS
                            verticalAlignment: Text.AlignVCenter
                            text: Dt.isoWeek(week.modelData.days[3].date)
                            font.features: {
                                "tnum": 1
                            }
                        }

                        // model-exempt: the days of one week: the whole grid is new when the month changes
                        Repeater {
                            model: week.modelData.days

                            delegate: Item {
                                id: day
                                required property var modelData
                                readonly property bool isToday: Cal.sameDay(modelData.date, popout.today)
                                readonly property bool isPicked: popout.picked !== null && Cal.sameDay(modelData.date, popout.picked)
                                readonly property bool isHoliday: Hol.name(modelData.date, popout.region) !== ""
                                width: popout.cell
                                height: Sizes.controlS

                                // A day is a button: Tab reaches it, Enter or Space pick it.
                                activeFocusOnTab: true
                                Accessible.role: Accessible.Button
                                Accessible.name: popout.format(modelData.date, "long")
                                Keys.onPressed: event => {
                                    if (Press.activates(event)) {
                                        popout.pick(day.modelData.date);
                                        event.accepted = true;
                                    }
                                }

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: day.isPicked ? Sizes.buttonS : Sizes.buttonM
                                    height: width
                                    radius: Sizes.circle(width)
                                    color: day.isToday ? Colours.text : Colours.fill(false, false, hover.hovered)

                                    // The keyboard's place: the ring around the day.
                                    FocusRing {
                                        target: day
                                        radius: parent.radius
                                    }
                                }
                                Rectangle {
                                    visible: day.isPicked
                                    anchors.centerIn: parent
                                    width: Sizes.controlS - Sizes.ringWidth
                                    height: width
                                    radius: Sizes.circle(height)
                                    color: "transparent"
                                    border.width: Sizes.ringWidth
                                    border.color: Colours.ring
                                }
                                // Every digit the same size (the grid's), today's bold on its filled circle.
                                PopoutText {
                                    role: day.isToday ? "title" : "body"
                                    anchors.centerIn: parent
                                    text: day.modelData.d
                                    color: day.isToday ? Colours.surface : Colours.text
                                    opacity: day.modelData.inMonth ? 1 : Colours.quietLevel
                                    font.pixelSize: Sizes.textS
                                    font.features: {
                                        "tnum": 1
                                    }
                                }
                                Rectangle {
                                    visible: day.isHoliday
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: parent.height - Sizes.spaceS - Sizes.ringWidth
                                    width: Sizes.spaceM
                                    height: 2
                                    radius: 1
                                    color: day.isToday ? Colours.surface : Colours.text
                                    opacity: day.modelData.inMonth ? 1 : Colours.quietLevel
                                }
                                HoverHandler {
                                    id: hover
                                    cursorShape: Qt.PointingHandCursor
                                }
                                TapHandler {
                                    onTapped: popout.pick(day.modelData.date)
                                }
                            }
                        }
                    }
                }
            }
        }

        Grid {
            anchors.centerIn: parent
            visible: popout.shownView !== "days"
            columns: 3
            columnSpacing: Sizes.spaceS
            rowSpacing: Sizes.spaceXL

            // model-exempt: the years or the twelve months of the picker: the whole grid is new when the view changes
            Repeater {
                model: popout.shownView === "years" ? Cal.years(popout.year) : 12

                delegate: PillButton {
                    required property var modelData
                    readonly property bool isYear: popout.shownView === "years"
                    width: (popout.width - Sizes.spaceL) / 3
                    text: isYear ? modelData : popout.locale.standaloneMonthName(modelData, Locale.ShortFormat)
                    on: isYear ? modelData === popout.today.getFullYear() : modelData === popout.today.getMonth() && popout.year === popout.today.getFullYear()
                    onClicked: {
                        if (isYear) {
                            popout.year = modelData;
                            popout.view = "months";
                        } else {
                            popout.month = modelData;
                            popout.view = "days";
                        }
                    }
                }
            }
        }
    }

    // The clicked day, or the next holiday; it folds open and shut.
    Fold {
        open: popout.noted !== null
        cfg: DriftSettings.motion
        width: popout.width
        spacing: popout.spacing

        PopoutDivider {
            width: popout.width
        }

        Column {
            width: popout.width
            spacing: Sizes.spaceXXS

            PopoutText {
                role: "title"
                objectName: "calendarNote"
                width: parent.width
                wrapMode: Text.WordWrap
                text: {
                    if (!popout.noted)
                        return "";
                    const name = Hol.name(popout.noted, popout.region);
                    if (!popout.picked)
                        return "Next holiday: " + name;
                    return name || "Week " + Dt.isoWeek(popout.noted);
                }
            }
            PopoutText {
                role: "quiet"
                text: popout.noted ? popout.format(popout.noted, popout.noted.getFullYear() === popout.today.getFullYear() ? "short" : "shortYear") + "  ·  " + Cal.away(Cal.daysBetween(popout.today, popout.noted)) : ""
            }
        }
    }

    // A notch is a step of the view (a month, a year, twelve years); a touchpad adds its small steps up to one.
    property real wheelAcc: 0
    WheelHandler {
        target: null
        onWheel: ev => {
            popout.wheelAcc += ev.angleDelta.y;
            if (Math.abs(popout.wheelAcc) >= 120) {
                popout.go(popout.wheelAcc > 0 ? -1 : 1);
                popout.wheelAcc = 0;
            }
        }
    }
}
