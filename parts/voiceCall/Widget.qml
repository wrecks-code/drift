import QtQuick
import "../../kit/qs"
import "../../kit/services"
import "voicecall.js" as V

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

    readonly property string popoutTitle: V.title(call)
    readonly property real popoutWidth: Sizes.popoutNormal
    readonly property Component popout: Component {
        Popout {
            source: root.source
        }
    }
}
