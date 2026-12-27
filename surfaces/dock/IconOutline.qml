import QtQuick
import "parts/dock/geometry.js" as Geo

// A light edge of the same width all round, following the icon's own shape (outline.frag): the
// focused app in the dock. Drawn from a padded copy of the icon, so the rim has room outside it.
// Plain QtQuick, so it renders off screen for a look at it.
Item {
    id: outline

    property url source
    // The icon's size in its own pixels.
    property real size
    // The edge's width in the icon's pixels, from the "Outline width" setting (normal: 3%).
    property real rim: 0

    width: size + 2 * Math.ceil(rim + 1)
    height: width

    Image {
        anchors.centerIn: parent
        width: outline.size
        height: outline.size
        sourceSize.width: Geo.iconSource(outline.size)
        sourceSize.height: Geo.iconSource(outline.size)
        fillMode: Image.PreserveAspectFit
        // Not asynchronous: icons come from Quickshell's pixmap provider, and a QPixmap must not be
        // made off the GUI thread (the dock crashed in QPixmap::load under QIcon::pixmap).
        source: outline.source
    }
    layer.enabled: visible
    layer.smooth: true
    layer.effect: ShaderEffect {
        property vector2d reach: Qt.vector2d(outline.rim / outline.width, outline.rim / outline.height)
        fragmentShader: Qt.resolvedUrl("outline.frag.qsb")
    }
}
