import QtQuick

// The one text of a popout or panel, styled by what it is, never by hand. `role`:
//   "panel"    the title of a panel that stands alone: a prompt, the password dialog (PanelCard)
//   "heading"  a popout's heading, a question inside a panel ("Still open", "Reboot anyway?")
//   "title"    a heading inside a popout or list: a day, a section, a menu's app, launcher groups
//   "body"     an item's main line
//   "quiet"    what goes under it: a time, a place, an empty or waiting line
// `zoom` is a surface's own scale (launcher size). Plain text; wrapping and eliding are the caller's.
Text {
    property string role: "body"
    property real zoom: 1

    textFormat: Text.PlainText
    color: role === "quiet" ? Colours.textSecondary : Colours.text
    font.family: DriftSettings.font
    font.pixelSize: (role === "panel" ? Sizes.textL : role === "heading" || role === "body" ? Sizes.textM : Sizes.textS) * zoom
    font.weight: role === "panel" || role === "heading" || role === "title" ? Font.DemiBold : Font.Normal
}
