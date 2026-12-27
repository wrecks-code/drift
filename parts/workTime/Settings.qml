import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit"
import "../../kit/qs"
import "../../kit/services"
import "defaults.js" as D
import "worktime.js" as W

DriftPage {
    id: page
    store: "driftWorkTime"
    defaults: D.defaults

    readonly property string workPath: W.path(page.v("workFile"), Paths.home)
    property var fileText: null
    readonly property string problem: W.problem(workPath, fileText, Now.today)

    readonly property LiveFile workFile: LiveFile {
        path: page.workPath
        onRead: text => page.fileText = text
        onGone: page.fileText = null
    }

    DriftCard {
        title: "Work file"
        visible: page.problem !== ""
        DriftNote { text: page.problem; kind: "warning" }
    }

    DriftCard {
        title: "Target"
        description: "Time left to the target, then overtime, and the break left"
        DriftSegments { page: page; key: "show" }
        DriftSelect { page: page; key: "targetHours" }
    }

    DriftCard {
        title: "Files"
        description: "Written by your own time tracking; changes show at once"
        DriftFolderRow { files: true; page: page; key: "workFile"; text: "Work file"; description: "JSON your time tracking writes: day, hours, at, checked_in"; placeholderText: "~/.local/state/worktime.json" }
        DriftFolderRow { files: true; page: page; key: "pauseFile"; text: "Break file"; description: "The unix time the break ends; there only during a break"; placeholderText: "~/.local/state/pause-until" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftBar" }
    }
}
