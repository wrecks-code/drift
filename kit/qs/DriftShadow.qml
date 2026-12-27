import QtQuick
import QtQuick.Effects

// The shared panel shadow (Appearance → Look → Shadow) plus the blur of the Focus style, as a
// layer effect: `layer.enabled: DriftSettings.shadow || ap.blur > 0.001`,
// `layer.effect: DriftShadow { driver: ap }`. `driver` is the Appear moving the item, or unset.
MultiEffect {
    property var driver: null

    shadowEnabled: DriftSettings.shadow
    shadowBlur: 0.7
    shadowOpacity: 0.55
    shadowVerticalOffset: 4
    shadowColor: Colours.shadow
    blurEnabled: (driver?.st.blur ?? 0) > 0
    blur: driver?.blur ?? 0
    blurMax: 32
}
