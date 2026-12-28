import QtQuick
import "services"

// The volume of the system sounds (kit/services SystemSounds) as a row with a mute button. Its text
// stays on the page, where the search reads it.
DriftSliderRow {
    objectName: "systemSounds"
    width: parent?.width ?? 0
    maximum: 100
    unit: "%"
    value: Math.round(SystemSounds.volume * 100)
    onEdited: v => SystemSounds.setVolume(v)

    readonly property ServiceRef ref: ServiceRef {
        service: SystemSounds
    }

    DriftIconButton {
        iconName: SystemSounds.muted ? "volume_off" : "volume_up"
        text: SystemSounds.muted ? "Unmute" : "Mute"
        anchors.verticalCenter: parent.verticalCenter
        onClicked: SystemSounds.toggleMute()
    }
}
