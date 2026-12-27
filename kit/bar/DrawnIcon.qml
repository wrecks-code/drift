import QtQuick
import "../qs/palette.js" as P

// The base of every drawn icon: a Canvas in `litColor`, drawn again when its size or colour
// changes, so it stays crisp after Settings → Bar → Size. The icon adds its own state and onPaint;
// shading, cuts, slashes and line weight come from draw.js.
Canvas {
    property color litColor: P.roles.on_surface
    renderStrategy: Canvas.Cooperative
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onLitColorChanged: requestPaint()
}
