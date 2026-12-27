import QtQuick

// The click-outside area of a window that opens and closes (Overlay, the switcher, the overview,
// the launcher, the desktop menu, a bar popout): a MouseArea over the whole window that reaches
// `Sizes.beyond` past it. Nothing is mapped on the other monitors (a window there stood over a
// fullscreen app). A click on another monitor closes it through binds.lua's click bind
// (SurfaceState); up to Hyprland 0.56 a nested one also handed that press to the window that
// holds the keyboard (Exclusive), at a point outside it, where this area takes it. `reach: false` keeps it to the window (the overview
// with a window on every monitor, Landing). Put it before the content, so the content takes its
// own clicks.
//
//   ClickOutside { onClicked: root.close("a click outside") }
MouseArea {
    property bool reach: true

    anchors.fill: parent
    anchors.margins: reach ? -Sizes.beyond : 0
}
