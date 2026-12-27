import QtQuick
import "../../kit"
import "../../kit/qs"

// The connected network as a QR code a phone's camera reads (the "WIFI:" text, network.js
// wifiQrText) and its password in plain text under it. `matrix`: the code's modules, one array of
// booleans per row (true = dark), from QrEncode.qml.
Column {
    id: root

    property string text: ""
    property string password: ""
    readonly property var matrix: encoder.matrix
    // The code's side in pixels, the quiet zone (4 modules) included.
    readonly property real side: Math.min(width, Ui.textM * 14)

    spacing: Ui.spaceS

    QrEncode {
        id: encoder
        text: root.text
    }

    Rectangle {
        objectName: "wifiQr"
        visible: root.matrix.length > 0
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.side
        height: root.side
        radius: Ui.radiusM
        // colour-exempt: a QR code is dark on light for every camera, whatever the theme
        color: "white"

        Canvas {
            id: canvas
            anchors.fill: parent
            readonly property var matrix: root.matrix
            onMatrixChanged: requestPaint()
            onWidthChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const m = matrix;
                const n = m.length;
                if (n === 0)
                    return;
                const cell = Math.floor(width / (n + 8));
                const off = Math.floor((width - cell * n) / 2);
                // colour-exempt: a QR code is dark on light for every camera, whatever the theme
                ctx.fillStyle = "black";
                for (let y = 0; y < n; y++)
                    for (let x = 0; x < n; x++)
                        if (m[y][x])
                            ctx.fillRect(off + x * cell, off + y * cell, cell, cell);
            }
        }
    }

    DriftLabel {
        objectName: "wifiPassword"
        visible: root.password !== ""
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: root.password
        font.family: Ui.monoFamily
    }
}
