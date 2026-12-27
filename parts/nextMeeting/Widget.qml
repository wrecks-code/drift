import QtQuick
import "../../kit/qs"

// drift · Next Meeting in the Drift bar: the countdown to today's next meeting (Meetings) and its
// title, "Now" for the first minutes of one that runs; hidden without one. A click opens the agenda
// (a click on a row opens that event, Join the meeting link, a refresh in its heading), a right
// click the settings.
MeetingPill {
    id: root

    property var bar: null

    readonly property Meetings meetingData: Meetings {
        conf: root.conf
    }
    meetings: meetingData

    readonly property real popoutWidth: Sizes.popoutNormal
    readonly property var popoutActions: [
        { icon: "refresh", text: "Refresh", run: () => root.meetingData.refetch() }
    ]
    readonly property Component popout: Component {
        Popout {
            look: root.look
            meetings: root.meetingData
            onOpen: (command, name) => root.bar?.launch(command, name)
        }
    }
}
