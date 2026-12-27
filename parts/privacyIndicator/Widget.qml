import QtQuick
import "../../kit/qs"

// drift · Privacy Indicator in the Drift bar: which apps use the screen, camera or microphone.
PrivacyPill {
    id: root

    readonly property Recording recordingData: Recording {}
    recording: recordingData

    // The slot this pill sits in (widget contract).
    property var bar
    // A click stops Drift's own screen recording; otherwise it opens the app list.
    function activate() {
        if (!(recordingData.ownRecording && recordingData.stopRecording()))
            bar?.openPopout();
    }

    readonly property real popoutWidth: Sizes.popoutNarrow
    readonly property Component popout: Component {
        Popout {
            look: root.look
            recording: root.recordingData
        }
    }
}
