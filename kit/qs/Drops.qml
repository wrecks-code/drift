import QtQuick

// The panel under pills that come apart like drops: one shape in the panel's colour from
// `shapes` ([{ x, y, w, h, neck }], x and y their centres; at most 16). `neck` is how far the liquid
// reaches between a pill and the one before it, in px: while it is large the two are one body, on
// the way to 0 the neck thins and snaps. The pills' content is drawn over it by its owner.
ShaderEffect {
    id: drops

    property var shapes: []

    readonly property vector2d size: Qt.vector2d(width, height)
    readonly property real count: shapes.length
    property color fill: DriftSettings.panel

    // Four shapes, one per column.
    function four(from) {
        const s = [0, 1, 2, 3].map(i => shapes[from + i] ?? { x: 0, y: 0, w: 0, h: 0 });
        const row = f => s.map(f);
        return Qt.matrix4x4(...row(v => v.x), ...row(v => v.y), ...row(v => v.w / 2), ...row(v => v.h / 2));
    }
    readonly property matrix4x4 a: four(0)
    readonly property matrix4x4 b: four(4)
    readonly property matrix4x4 c: four(8)
    readonly property matrix4x4 d: four(12)
    // api: drops.frag
    readonly property matrix4x4 necks: {
        const n = i => shapes[i]?.neck ?? 0;
        const row = r => [0, 1, 2, 3].map(col => n(4 * col + r));
        return Qt.matrix4x4(...row(0), ...row(1), ...row(2), ...row(3));
    }

    fragmentShader: Qt.resolvedUrl("drops.frag.qsb")
}
