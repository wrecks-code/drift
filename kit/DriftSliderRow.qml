import QtQuick
import "qs"
import "qs/valuekeys.js" as ValueKeys

// A row with a slider at its right edge, - and + on either side and the value after it; in a row too
// narrow for that the slider goes below the text, at the row's full width. At the minimum,
// `minimumLabel` ("Off") shows instead of the value.
DriftRow {
    id: root

    property string minimumLabel: ""
    property real value: 0
    property real minimum: 0
    property real maximum: 100
    property real step: 1
    property string unit: ""
    // The unit at exactly 1 ("day" where `unit` is "days"); empty: `unit` for every value.
    property string unitOne: ""
    readonly property real controlWidth: Ui.sliderWidth + 2 * (Sizes.buttonM + Ui.spaceS)
    readonly property bool compact: width - 2 * paddingH - controlWidth - Ui.spaceS - valueLabel.width - Ui.rowContentSpacing < Ui.buttonGroupCompactThreshold
    readonly property real current: track.current
    readonly property real stepAmount: step > 0 ? step : 1
    // As many decimals as the step has (0.5 shows 7.5, 1 shows 8).
    readonly property int stepDecimals: {
        const s = String(stepAmount);
        return s.indexOf(".") < 0 ? 0 : s.length - s.indexOf(".") - 1;
    }
    // The user's change, while dragging too: the one signal every value row has.
    signal edited(real value)
    // A drag with the pointer starts and ends: the steps between are one change.
    signal editingStarted
    signal editingFinished

    // The number as the label shows it: rounded to the step's decimals, no trailing zeros beyond them.
    function format(v) {
        return v.toFixed(stepDecimals);
    }
    // The value as the label shows it.
    function valueText(v) {
        if (minimumLabel !== "" && v === minimum)
            return minimumLabel;
        const u = v === 1 && unitOne !== "" ? unitOne : unit;
        return format(v) + (u === "" || u === "%" ? u : " " + u);
    }
    // Rounded to the step, counted from the minimum; toFixed drops float noise (0.1 + 0.2).
    function clamp(v) {
        const stepped = Math.round((v - minimum) / stepAmount) * stepAmount + minimum;
        return Math.max(minimum, Math.min(maximum, Number(stepped.toFixed(stepDecimals + 6))));
    }
    function nudge(direction) {
        const next = clamp(track.current + direction * stepAmount);
        if (next === track.current)
            return;
        track.current = next;
        edited(next);
    }
    function setTo(v) {
        const next = clamp(v);
        if (next === track.current)
            return;
        track.current = next;
        edited(next);
    }
    function resync() {
        track.current = clamp(value);
    }
    onValueChanged: resync()
    Component.onCompleted: resync()

    Item {
        id: beside
        width: root.compact ? 0 : root.controlWidth
        height: root.compact ? 0 : controls.height
        visible: !root.compact
        anchors.verticalCenter: parent.verticalCenter
    }
    // As wide as its widest value, always: the slider beside it stays where it is while it is dragged.
    DriftLabel {
        id: valueLabel
        objectName: "sliderValue"
        width: Math.ceil(Math.max(Ui.sliderValueWidth, lowest.advanceWidth, second.advanceWidth, highest.advanceWidth))
        horizontalAlignment: Text.AlignRight
        wrapMode: Text.NoWrap
        text: root.valueText(root.current)
        font.pixelSize: Ui.textM
        font.features: { "tnum": 1 }
        color: Ui.surfaceVariantText
        opacity: root.enabled ? 1 : Ui.disabledLevel
        anchors.verticalCenter: parent.verticalCenter

        TextMetrics {
            id: lowest
            font: valueLabel.font
            text: root.valueText(root.minimum)
        }
        // The lowest number where `minimumLabel` stands in for the minimum.
        TextMetrics {
            id: second
            font: valueLabel.font
            text: root.valueText(root.minimum + root.stepAmount)
        }
        TextMetrics {
            id: highest
            font: valueLabel.font
            text: root.valueText(root.maximum)
        }
    }

    below: Item {
        id: under
        width: parent.width
        height: root.compact ? controls.height : 0
        visible: root.compact
    }

    Row {
        id: controls
        parent: root.compact ? under : beside
        width: parent.width
        spacing: Ui.spaceS

        DriftIconButton {
            iconName: "remove"
            text: "Decrease"
            enabled: root.enabled && track.current > root.minimum
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.nudge(-1)
        }

        Item {
            id: track

            property real current: 0
            readonly property real fraction: root.maximum > root.minimum ? (current - root.minimum) / (root.maximum - root.minimum) : 0

            function valueAt(x) {
                return root.clamp(root.minimum + Math.max(0, Math.min(1, x / width)) * (root.maximum - root.minimum));
            }

            width: parent.width - 2 * (Sizes.buttonM + parent.spacing)
            height: Sizes.buttonM
            anchors.verticalCenter: parent.verticalCenter
            activeFocusOnTab: root.enabled
            Accessible.role: Accessible.Slider
            Accessible.name: root.text
            // The settings app's one slider key table: Up and Down belong to the focused slider.
            Keys.onPressed: event => {
                const to = ValueKeys.slider(event.key, track.current, root.minimum, root.maximum, root.stepAmount, true);
                if (!isNaN(to)) {
                    root.setTo(to);
                    event.accepted = true;
                }
            }

            SliderTrack {
                width: parent.width
                anchors.verticalCenter: parent.verticalCenter
                value: track.fraction
                pressed: drag.pressed
                focused: track.activeFocus
            }

            MouseArea {
                id: drag
                anchors.fill: parent
                enabled: root.enabled
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                function take(x) {
                    const v = track.valueAt(x);
                    if (v !== track.current) {
                        track.current = v;
                        root.edited(v);
                    }
                }
                property bool dragging: false
                function finish() {
                    if (dragging) {
                        dragging = false;
                        root.editingFinished();
                    }
                }
                onPressed: mouse => {
                    dragging = true;
                    root.editingStarted();
                    take(mouse.x);
                }
                onPositionChanged: mouse => take(mouse.x)
                onReleased: finish()
                onCanceled: finish()
                Component.onDestruction: finish()
                onWheel: wheel => {
                    if (root.wheelEnabled)
                        root.nudge(wheel.angleDelta.y > 0 ? 1 : -1);
                    else
                        wheel.accepted = false;
                }
            }
        }

        DriftIconButton {
            iconName: "add"
            text: "Increase"
            enabled: root.enabled && track.current < root.maximum
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.nudge(1)
        }
    }
}
