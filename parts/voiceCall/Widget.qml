import QtQuick
import "../../kit/qs"
import "../../kit/services"

// drift · Voice Call in the Drift bar: the Discord call the user is in (kit/services/DiscordCall).
VoiceCallPill {
    id: root

    readonly property ServiceRef callRef: ServiceRef {
        service: DiscordCall
    }
    source: DiscordCall

    function quickAction() {
        source.toggleMute();
    }

    readonly property bool popoutBare: true
    readonly property real popoutWidth: Sizes.popoutNormal
    readonly property Component popout: Component {
        Popout {
            discord: root.source
        }
    }
}
