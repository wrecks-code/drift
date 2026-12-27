import QtQuick

// The card of a prompt (Wi-Fi password, Bluetooth pairing) without its window: a PanelCard
// at a prompt's width with its icon and title, then the prompt's own rows (the children).
PanelCard {
    implicitWidth: Sizes.prompt
    focus: true
}
