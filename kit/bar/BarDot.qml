import QtQuick
import "../qs/look.js" as L

// The dot between groups inside one pill (CPU • GPU • RAM, drives): a mark, not text, so it is
// small and muted. Padding sets the air around it. Never at a pill's end: what stands between two
// widgets is the bar's separator (kit/bar/layout.js), else the two read as two dots.
BarText {
    text: "•"
    color: look.mutedColor ?? L.defaults.mutedColor
    font.pixelSize: look.textS ?? L.defaults.smallTextSize
}
