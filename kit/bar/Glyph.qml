import QtQuick
import "draw.js" as Draw
import "../qs/palette.js" as P

// Flat drawn icons in the weather/moon style. State is carried by shape:
// lit vs dim parts, dots, slashes, crosses. Each part is filled on its own,
// because overlapping subpaths in one QML Canvas path leave holes. Host-free: the colour comes
// in as `litColor`.
DrawnIcon {
    id: g
    property string kind: ""
    property int level: 0
    property real value: 0
    property bool flag: false
    property bool busy: false
    property bool warn: false
    property string variant: ""
    property int pulse: 1
    property bool blinkOn: true
    // "Reduce motion": "connecting" and "busy" hold one steady frame instead of cycling.
    property bool still: false
    onStillChanged: if (still) {
        pulse = 2;
        blinkOn = true;
        requestPaint();
    }
    // The unlit part of a drawn icon: a meter's track.
    readonly property color dimColor: Qt.alpha(litColor, P.states.track)
    onKindChanged: requestPaint()
    onLevelChanged: requestPaint()
    onValueChanged: requestPaint()
    onFlagChanged: requestPaint()
    onBusyChanged: {
        blinkOn = true;
        requestPaint();
    }
    onWarnChanged: requestPaint()
    onVariantChanged: requestPaint()
    onPulseChanged: requestPaint()
    onBlinkOnChanged: requestPaint()

    Timer {
        running: g.visible && !g.still && (g.kind === "connecting" || g.busy)
        interval: 450
        repeat: true
        onTriggered: {
            g.pulse = g.pulse % 3 + 1;
            g.blinkOn = !g.blinkOn;
        }
    }

    function shadeRect(ctx, x, y, w, h) {
        Draw.shade(ctx, x, y, w, h);
    }

    function cut(ctx, draw) {
        Draw.cut(ctx, draw);
    }

    function slash(ctx, s) {
        Draw.slash(ctx, s, litColor);
    }

    function circle(ctx, x, y, r) {
        ctx.beginPath();
        ctx.arc(x, y, r, 0, 2 * Math.PI);
        ctx.fill();
    }

    function band(ctx, cx, cy, r0, r1) {
        const a0 = -Math.PI * 0.75;
        const a1 = -Math.PI * 0.25;
        ctx.beginPath();
        if (r0 <= 0) {
            ctx.moveTo(cx, cy);
            ctx.arc(cx, cy, r1, a0, a1, false);
        } else {
            ctx.arc(cx, cy, r1, a0, a1, false);
            ctx.arc(cx, cy, r0, a1, a0, true);
        }
        ctx.closePath();
        ctx.fill();
    }

    function drawWifi(ctx, s, lit) {
        const R = s * 0.70;
        const bands = [[0, 0.34], [0.48, 0.68], [0.82, 1]];
        for (let i = 0; i < 3; i++) {
            ctx.fillStyle = i < lit ? litColor : dimColor;
            band(ctx, s / 2, s * 0.86, bands[i][0] * R, bands[i][1] * R);
        }
    }

    function drawEthernet(ctx, s) {
        ctx.fillStyle = litColor;
        ctx.fillRect(0.37 * s, 0.12 * s, 0.26 * s, 0.22 * s);
        ctx.fillRect(0.10 * s, 0.66 * s, 0.26 * s, 0.22 * s);
        ctx.fillRect(0.64 * s, 0.66 * s, 0.26 * s, 0.22 * s);
        ctx.fillRect(0.47 * s, 0.34 * s, 0.06 * s, 0.18 * s);
        ctx.fillRect(0.20 * s, 0.46 * s, 0.60 * s, 0.06 * s);
        ctx.fillRect(0.20 * s, 0.46 * s, 0.06 * s, 0.20 * s);
        ctx.fillRect(0.74 * s, 0.46 * s, 0.06 * s, 0.20 * s);
    }

    function drawVpn(ctx, s) {
        ctx.fillStyle = litColor;
        ctx.beginPath();
        ctx.moveTo(0.5 * s, 0.08 * s);
        ctx.lineTo(0.84 * s, 0.2 * s);
        ctx.lineTo(0.84 * s, 0.48 * s);
        ctx.bezierCurveTo(0.84 * s, 0.7 * s, 0.68 * s, 0.84 * s, 0.5 * s, 0.93 * s);
        ctx.bezierCurveTo(0.32 * s, 0.84 * s, 0.16 * s, 0.7 * s, 0.16 * s, 0.48 * s);
        ctx.lineTo(0.16 * s, 0.2 * s);
        ctx.closePath();
        ctx.fill();
        shadeRect(ctx, 0.5 * s, 0, s, s);
        cut(ctx, () => {
            circle(ctx, 0.5 * s, 0.42 * s, 0.09 * s);
            ctx.beginPath();
            ctx.moveTo(0.45 * s, 0.46 * s);
            ctx.lineTo(0.55 * s, 0.46 * s);
            ctx.lineTo(0.57 * s, 0.68 * s);
            ctx.lineTo(0.43 * s, 0.68 * s);
            ctx.closePath();
            ctx.fill();
        });
    }

    function runePath(ctx, s) {
        ctx.beginPath();
        ctx.moveTo(0.29 * s, 0.31 * s);
        ctx.lineTo(0.69 * s, 0.67 * s);
        ctx.lineTo(0.49 * s, 0.86 * s);
        ctx.lineTo(0.49 * s, 0.14 * s);
        ctx.lineTo(0.69 * s, 0.33 * s);
        ctx.lineTo(0.29 * s, 0.69 * s);
    }

    // Dots either side = a device is connected; blinking dots = connecting.
    // With a headset battery (value >= 0) the charge is drawn into the icon:
    // "fill" lights the rune from the bottom up to the charge, "bar" and
    // "segments" replace the right dot with a gauge.
    function drawBluetooth(ctx, s) {
        const battery = flag && value >= 0 && (variant === "fill" || variant === "bar" || variant === "segments");
        ctx.lineWidth = Math.max(1, s * 0.10);
        ctx.lineCap = "round";
        ctx.lineJoin = "round";
        if (battery && variant === "fill") {
            ctx.strokeStyle = dimColor;
            runePath(ctx, s);
            ctx.stroke();
            ctx.save();
            ctx.beginPath();
            ctx.rect(0, (0.91 - value * 0.82) * s, s, s);
            ctx.clip();
            ctx.strokeStyle = litColor;
            runePath(ctx, s);
            ctx.stroke();
            ctx.restore();
        } else {
            ctx.strokeStyle = litColor;
            runePath(ctx, s);
            ctx.stroke();
        }
        ctx.fillStyle = litColor;
        if (!(flag || (busy && blinkOn)))
            return;
        circle(ctx, 0.11 * s, 0.5 * s, s * 0.07);
        if (battery && variant === "bar") {
            const x = 0.85 * s, y = 0.16 * s, w = 0.11 * s, h = 0.68 * s;
            ctx.fillStyle = dimColor;
            Draw.fillRRect(ctx, x, y, w, h, w / 2);
            ctx.save();
            ctx.beginPath();
            ctx.rect(x, y + h * (1 - value), w, h * value);
            ctx.clip();
            ctx.fillStyle = litColor;
            Draw.fillRRect(ctx, x, y, w, h, w / 2);
            ctx.restore();
        } else if (battery && variant === "segments") {
            const lit = Math.ceil(value * 4);
            const centres = [0.77, 0.59, 0.41, 0.23];
            for (let i = 0; i < 4; i++) {
                ctx.fillStyle = i < lit ? litColor : dimColor;
                Draw.fillRRect(ctx, 0.855 * s, (centres[i] - 0.06) * s, 0.12 * s, 0.12 * s, 0.03 * s);
            }
        } else {
            circle(ctx, 0.89 * s, 0.5 * s, s * 0.07);
        }
    }

    function drawCross(ctx, s) {
        ctx.strokeStyle = litColor;
        ctx.lineCap = "round";
        ctx.lineWidth = Math.max(1, s * 0.09);
        ctx.beginPath();
        ctx.moveTo(0.66 * s, 0.38 * s);
        ctx.lineTo(0.90 * s, 0.62 * s);
        ctx.moveTo(0.90 * s, 0.38 * s);
        ctx.lineTo(0.66 * s, 0.62 * s);
        ctx.stroke();
    }

    function drawSpeaker(ctx, s) {
        ctx.fillStyle = litColor;
        ctx.fillRect(0.08 * s, 0.36 * s, 0.22 * s, 0.28 * s);
        ctx.beginPath();
        ctx.moveTo(0.28 * s, 0.36 * s);
        ctx.lineTo(0.52 * s, 0.14 * s);
        ctx.lineTo(0.52 * s, 0.86 * s);
        ctx.lineTo(0.28 * s, 0.64 * s);
        ctx.closePath();
        ctx.fill();
        shadeRect(ctx, 0, 0, 0.30 * s, s);
        if (level === 0) {
            drawCross(ctx, s);
            return;
        }
        ctx.strokeStyle = litColor;
        ctx.lineCap = "round";
        ctx.lineWidth = Math.max(1, s * 0.09);
        const a = Math.PI * 0.27;
        ctx.beginPath();
        ctx.arc(0.52 * s, 0.5 * s, 0.17 * s, -a, a, false);
        ctx.stroke();
        if (level === 2) {
            ctx.beginPath();
            ctx.arc(0.52 * s, 0.5 * s, 0.35 * s, -a, a, false);
            ctx.stroke();
        }
    }

    function drawHeadphones(ctx, s) {
        ctx.strokeStyle = litColor;
        ctx.fillStyle = litColor;
        ctx.lineWidth = Math.max(1, s * 0.09);
        ctx.beginPath();
        ctx.arc(0.5 * s, 0.55 * s, 0.36 * s, Math.PI, 2 * Math.PI, false);
        ctx.stroke();
        Draw.fillRRect(ctx, 0.10 * s, 0.50 * s, 0.22 * s, 0.38 * s, 0.07 * s);
        Draw.fillRRect(ctx, 0.68 * s, 0.50 * s, 0.22 * s, 0.38 * s, 0.07 * s);
        shadeRect(ctx, 0, 0.72 * s, s, s);
        if (level === 0)
            slash(ctx, s);
    }

    // Headset (USB gaming headset): the headphones plus a mic boom from the left cup.
    function drawHeadset(ctx, s) {
        drawHeadphones(ctx, s);
        if (level === 0)
            return;
        ctx.strokeStyle = litColor;
        ctx.fillStyle = litColor;
        ctx.lineWidth = Math.max(1.5, s * 0.10);
        ctx.lineCap = "round";
        ctx.beginPath();
        ctx.moveTo(0.21 * s, 0.84 * s);
        ctx.quadraticCurveTo(0.25 * s, 0.93 * s, 0.46 * s, 0.91 * s);
        ctx.stroke();
        circle(ctx, 0.52 * s, 0.90 * s, 0.085 * s);
    }

    // Sound through a monitor (HDMI / DisplayPort): the screen with the speaker's waves cut in,
    // as many as the speaker shows; muted = slash.
    function drawDisplay(ctx, s) {
        ctx.fillStyle = litColor;
        Draw.fillRRect(ctx, 0.06 * s, 0.14 * s, 0.88 * s, 0.56 * s, 0.07 * s);
        ctx.fillRect(0.44 * s, 0.68 * s, 0.12 * s, 0.12 * s);
        Draw.fillRRect(ctx, 0.26 * s, 0.78 * s, 0.48 * s, 0.08 * s, 0.04 * s);
        shadeRect(ctx, 0, 0.56 * s, s, s);
        if (level === 0) {
            slash(ctx, s);
            return;
        }
        const a = Math.PI * 0.27;
        cut(ctx, () => {
            ctx.lineWidth = Math.max(1, s * 0.07);
            ctx.lineCap = "round";
            ctx.beginPath();
            ctx.arc(0.36 * s, 0.42 * s, 0.11 * s, -a, a, false);
            ctx.stroke();
            if (level === 2) {
                ctx.beginPath();
                ctx.arc(0.36 * s, 0.42 * s, 0.23 * s, -a, a, false);
                ctx.stroke();
            }
        });
    }

    function drawMic(ctx, s) {
        ctx.fillStyle = litColor;
        ctx.strokeStyle = litColor;
        Draw.mic(ctx, s, true);
        if (flag)
            slash(ctx, s);
    }

    // Brightness: disc always; low = no rays, medium = short rays, high = long rays.
    function drawSun(ctx, s) {
        ctx.fillStyle = litColor;
        ctx.strokeStyle = litColor;
        const r = s * 0.2;
        circle(ctx, s / 2, s / 2, r);
        if (level === 1)
            return;
        const len = level === 3 ? 2.05 : 1.7;
        ctx.lineWidth = Math.max(1, r * 0.32);
        ctx.lineCap = "round";
        ctx.beginPath();
        for (let i = 0; i < 8; i++) {
            const a = i * Math.PI / 4;
            ctx.moveTo(s / 2 + Math.cos(a) * r * 1.45, s / 2 + Math.sin(a) * r * 1.45);
            ctx.lineTo(s / 2 + Math.cos(a) * r * len, s / 2 + Math.sin(a) * r * len);
        }
        ctx.stroke();
    }

    function drawBulb(ctx, s) {
        ctx.fillStyle = litColor;
        circle(ctx, 0.5 * s, 0.40 * s, 0.28 * s);
        ctx.fillRect(0.38 * s, 0.58 * s, 0.24 * s, 0.18 * s);
        Draw.fillRRect(ctx, 0.41 * s, 0.79 * s, 0.18 * s, 0.09 * s, 0.03 * s);
        shadeRect(ctx, 0, 0.60 * s, s, s);
    }

    function drawKeyboard(ctx, s) {
        ctx.fillStyle = litColor;
        Draw.fillRRect(ctx, 0.06 * s, 0.24 * s, 0.88 * s, 0.52 * s, 0.08 * s);
        cut(ctx, () => {
            for (let row = 0; row < 2; row++)
                for (let col = 0; col < 5; col++)
                    ctx.fillRect((0.15 + col * 0.15) * s, (0.33 + row * 0.13) * s, 0.09 * s, 0.08 * s);
            ctx.fillRect(0.28 * s, 0.60 * s, 0.44 * s, 0.07 * s);
        });
    }

    // A gamepad: two grips, the pad cut out on the left, two buttons on the right.
    function drawController(ctx, s) {
        ctx.fillStyle = litColor;
        ctx.beginPath();
        ctx.moveTo(0.28 * s, 0.24 * s);
        ctx.lineTo(0.72 * s, 0.24 * s);
        ctx.bezierCurveTo(0.90 * s, 0.24 * s, 0.98 * s, 0.56 * s, 0.97 * s, 0.70 * s);
        ctx.bezierCurveTo(0.96 * s, 0.86 * s, 0.80 * s, 0.86 * s, 0.72 * s, 0.74 * s);
        ctx.lineTo(0.66 * s, 0.65 * s);
        ctx.lineTo(0.34 * s, 0.65 * s);
        ctx.lineTo(0.28 * s, 0.74 * s);
        ctx.bezierCurveTo(0.20 * s, 0.86 * s, 0.04 * s, 0.86 * s, 0.03 * s, 0.70 * s);
        ctx.bezierCurveTo(0.02 * s, 0.56 * s, 0.10 * s, 0.24 * s, 0.28 * s, 0.24 * s);
        ctx.closePath();
        ctx.fill();
        cut(ctx, () => {
            ctx.fillRect(0.20 * s, 0.41 * s, 0.22 * s, 0.07 * s);
            ctx.fillRect(0.275 * s, 0.335 * s, 0.07 * s, 0.22 * s);
            circle(ctx, 0.74 * s, 0.38 * s, 0.05 * s);
            circle(ctx, 0.65 * s, 0.50 * s, 0.05 * s);
        });
    }

    function drawMouse(ctx, s) {
        ctx.fillStyle = litColor;
        Draw.fillRRect(ctx, 0.24 * s, 0.07 * s, 0.52 * s, 0.86 * s, 0.26 * s);
        cut(ctx, () => Draw.fillRRect(ctx, 0.46 * s, 0.20 * s, 0.08 * s, 0.20 * s, 0.04 * s));
        shadeRect(ctx, 0, 0.48 * s, s, s);
    }

    // A bolt by itself: what stands beside it is charging.
    function drawBolt(ctx, s) {
        ctx.fillStyle = litColor;
        ctx.beginPath();
        ctx.moveTo(0.60 * s, 0.06 * s);
        ctx.lineTo(0.20 * s, 0.56 * s);
        ctx.lineTo(0.47 * s, 0.56 * s);
        ctx.lineTo(0.40 * s, 0.94 * s);
        ctx.lineTo(0.80 * s, 0.42 * s);
        ctx.lineTo(0.53 * s, 0.42 * s);
        ctx.closePath();
        ctx.fill();
    }

    // Laptop battery: outline with the charge inside; charging = bolt, low = "!".
    function drawBattery(ctx, s) {
        const x = 0.04 * s, y = 0.24 * s, w = 0.82 * s, h = 0.52 * s;
        const t = Math.max(1, Math.round(s * 0.06));
        const gap = Math.max(1, Math.round(s * 0.045));
        ctx.fillStyle = litColor;
        Draw.fillRRect(ctx, x + w - 0.02 * s, y + h * 0.28, 0.10 * s, h * 0.44, 0.02 * s);
        Draw.fillRRect(ctx, x, y, w, h, 0.08 * s);
        cut(ctx, () => Draw.fillRRect(ctx, x + t, y + t, w - 2 * t, h - 2 * t, 0.05 * s));
        const iw = (w - 2 * (t + gap)) * Math.max(0, Math.min(1, value));
        if (iw > 0) {
            ctx.fillStyle = litColor;
            Draw.fillRRect(ctx, x + t + gap, y + t + gap, iw, h - 2 * (t + gap), Math.min(0.03 * s, iw / 2));
        }
        batteryMark(ctx, s, 0.45, 0.50, 0.9);
    }

    // Bolt while charging, "!" when low, centred on (cx, cy) and scaled by k.
    function batteryMark(ctx, s, cx, cy, k) {
        const px = dx => (cx + dx * k) * s;
        const py = dy => (cy + dy * k) * s;
        const bolt = () => {
            ctx.beginPath();
            ctx.moveTo(px(0.05), py(-0.20));
            ctx.lineTo(px(-0.13), py(0.03));
            ctx.lineTo(px(-0.01), py(0.03));
            ctx.lineTo(px(-0.07), py(0.20));
            ctx.lineTo(px(0.13), py(-0.04));
            ctx.lineTo(px(0.01), py(-0.04));
            ctx.closePath();
            ctx.fill();
        };
        if (flag) {
            cut(ctx, () => {
                ctx.lineWidth = s * 0.10;
                ctx.lineJoin = "round";
                bolt();
                ctx.stroke();
            });
            ctx.fillStyle = litColor;
            bolt();
        } else if (warn) {
            cut(ctx, () => {
                Draw.fillRRect(ctx, px(-0.08), py(-0.21), 0.16 * k * s, 0.30 * k * s, 0.05 * k * s);
                circle(ctx, px(0), py(0.13), 0.09 * k * s);
            });
            ctx.fillStyle = litColor;
            Draw.fillRRect(ctx, px(-0.04), py(-0.17), 0.08 * k * s, 0.22 * k * s, 0.03 * k * s);
            circle(ctx, px(0), py(0.13), 0.045 * k * s);
        }
    }

    function drawCafe(ctx, s) {
        ctx.fillStyle = litColor;
        ctx.strokeStyle = litColor;
        ctx.beginPath();
        ctx.moveTo(0.12 * s, 0.38 * s);
        ctx.lineTo(0.66 * s, 0.38 * s);
        ctx.lineTo(0.66 * s, 0.66 * s);
        ctx.quadraticCurveTo(0.66 * s, 0.86 * s, 0.46 * s, 0.86 * s);
        ctx.lineTo(0.32 * s, 0.86 * s);
        ctx.quadraticCurveTo(0.12 * s, 0.86 * s, 0.12 * s, 0.66 * s);
        ctx.closePath();
        ctx.fill();
        shadeRect(ctx, 0, 0.70 * s, s, s);
        ctx.lineWidth = Math.max(1, s * 0.08);
        ctx.lineCap = "round";
        ctx.beginPath();
        ctx.arc(0.70 * s, 0.56 * s, 0.12 * s, -Math.PI / 2, Math.PI / 2, false);
        ctx.stroke();
        ctx.beginPath();
        for (const x of [0.30, 0.48]) {
            ctx.moveTo(x * s, 0.28 * s);
            ctx.quadraticCurveTo((x - 0.06) * s, 0.20 * s, x * s, 0.12 * s);
        }
        ctx.stroke();
    }

    function drawDnd(ctx, s) {
        ctx.fillStyle = litColor;
        circle(ctx, 0.5 * s, 0.5 * s, 0.40 * s);
        shadeRect(ctx, 0, 0.66 * s, s, s);
        cut(ctx, () => Draw.fillRRect(ctx, 0.26 * s, 0.44 * s, 0.48 * s, 0.12 * s, 0.05 * s));
    }

    // A day of the calendar: two rings, a header band, a window with a mark in it: the day
    // ("calendar", a meeting) or a bar across it ("allday", events without a time).
    function drawCalendar(ctx, s, allDay) {
        ctx.fillStyle = litColor;
        Draw.fillRRect(ctx, 0.12 * s, 0.16 * s, 0.76 * s, 0.76 * s, 0.12 * s);
        shadeRect(ctx, 0, 0.16 * s, s, 0.2 * s);
        for (const x of [0.28, 0.60])
            Draw.fillRRect(ctx, x * s, 0.06 * s, 0.12 * s, 0.2 * s, 0.05 * s);
        cut(ctx, () => Draw.fillRRect(ctx, 0.24 * s, 0.46 * s, 0.52 * s, 0.34 * s, 0.05 * s));
        ctx.fillStyle = litColor;
        if (allDay)
            Draw.fillRRect(ctx, 0.30 * s, 0.56 * s, 0.40 * s, 0.14 * s, 0.04 * s);
        else
            Draw.fillRRect(ctx, 0.54 * s, 0.54 * s, 0.14 * s, 0.14 * s, 0.03 * s);
    }

    // A clock face with its hands cut out; "timer" has the stopwatch button on top, "overtime" a
    // plus in a gap at the top right.
    function drawClock(ctx, s, mode) {
        const cx = 0.5 * s;
        const cy = (mode === "timer" ? 0.56 : 0.5) * s;
        const r = (mode === "timer" ? 0.36 : 0.40) * s;
        ctx.fillStyle = litColor;
        circle(ctx, cx, cy, r);
        shadeRect(ctx, 0, cy + 0.12 * s, s, s);
        if (mode === "timer")
            Draw.fillRRect(ctx, 0.40 * s, 0.04 * s, 0.20 * s, 0.10 * s, 0.03 * s);
        cut(ctx, () => {
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
            ctx.lineWidth = s * 0.09;
            ctx.beginPath();
            ctx.moveTo(cx, cy - 0.22 * s);
            ctx.lineTo(cx, cy);
            ctx.lineTo(cx + 0.15 * s, cy + 0.08 * s);
            ctx.stroke();
            if (mode === "overtime") {
                ctx.beginPath();
                ctx.arc(0.78 * s, 0.22 * s, 0.22 * s, 0, 2 * Math.PI);
                ctx.fill();
            }
        });
        if (mode === "overtime") {
            ctx.strokeStyle = litColor;
            ctx.lineCap = "round";
            ctx.lineWidth = s * 0.08;
            ctx.beginPath();
            ctx.moveTo(0.78 * s, 0.11 * s);
            ctx.lineTo(0.78 * s, 0.33 * s);
            ctx.moveTo(0.67 * s, 0.22 * s);
            ctx.lineTo(0.89 * s, 0.22 * s);
            ctx.stroke();
        }
    }

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const s = Math.min(width, height);
        switch (kind) {
        case "wifi":
            drawWifi(ctx, s, level);
            break;
        case "connecting":
            // The bars count up while connecting so the state shows without colour.
            drawWifi(ctx, s, pulse);
            break;
        case "off":
            drawWifi(ctx, s, 0);
            slash(ctx, s);
            break;
        case "ethernet":
            drawEthernet(ctx, s);
            break;
        case "vpn":
            drawVpn(ctx, s);
            break;
        case "bluetooth":
            drawBluetooth(ctx, s);
            break;
        case "speaker":
            drawSpeaker(ctx, s);
            break;
        case "headphones":
            drawHeadphones(ctx, s);
            break;
        case "headset":
            drawHeadset(ctx, s);
            break;
        case "display":
            drawDisplay(ctx, s);
            break;
        case "mic":
            drawMic(ctx, s);
            break;
        case "sun":
            drawSun(ctx, s);
            break;
        case "bulb":
            drawBulb(ctx, s);
            break;
        case "keyboard":
            drawKeyboard(ctx, s);
            break;
        case "controller":
            drawController(ctx, s);
            break;
        case "mouse":
            drawMouse(ctx, s);
            break;
        case "bolt":
            drawBolt(ctx, s);
            break;
        case "battery":
            drawBattery(ctx, s);
            break;
        case "cafe":
            drawCafe(ctx, s);
            break;
        case "dnd":
            drawDnd(ctx, s);
            break;
        case "calendar":
        case "allday":
            drawCalendar(ctx, s, kind === "allday");
            break;
        case "clock":
        case "timer":
        case "overtime":
            drawClock(ctx, s, kind);
            break;
        }
    }
}
