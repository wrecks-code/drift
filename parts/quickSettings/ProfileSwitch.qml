import QtQuick
import "../../kit/qs"
import "../../kit/services/power.js" as P

// Quick Settings' power profile: one segment per profile power-profiles-daemon offers (power
// saver, balanced, performance; two on a machine without a performance mode), the active one filled
// with a filled icon and a bold name, so it reads without colour (kit/qs Segments). A click, or Left,
// Right, Home and End, set that profile. A line
// below names the program that holds the profile (GameMode and the like); a click releases it.
// A segment rather than a tile: all choices and the active one show at once, any is one click away.
Column {
    id: pp

    // The daemon's profiles in order, the active one and who holds it (kit/services/Power.qml).
    property var profiles: []
    property string profile: ""
    property string holdLine: ""

    signal picked(string profile)

    spacing: Sizes.spaceSM

    // One Segments (kit/qs): the Performance tabs answer the same keys.
    Segments {
        objectName: "profileSegments"
        width: pp.width
        model: pp.profiles.map(p => ({ key: p, label: P.PROFILE_LABELS[p] ?? p, icon: P.PROFILE_ICONS[p] ?? "" }))
        current: pp.profile
        itemName: "profile-"
        // The active one again only releases a hold.
        onPicked: key => {
            if (key !== pp.profile || pp.holdLine !== "")
                pp.picked(key);
        }
    }

    Row {
        objectName: "profileHold"
        visible: pp.holdLine !== ""
        x: Sizes.spaceSM
        width: pp.width - 2 * Sizes.spaceSM
        spacing: Sizes.spaceSM

        MaterialIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: "lock"
            size: Sizes.iconS
        }
        PopoutText {
            id: holdText
            role: "quiet"
            anchors.verticalCenter: parent.verticalCenter
            // size-exempt: the switch's inset on both sides
            width: parent.width - 20
            elide: Text.ElideRight
            text: pp.holdLine
        }
    }
}
