import QtQuick
import qs.kit

DriftPage {
    id: page

    TextSource {
        id: file
        name: page.v("path")
    }

    DriftCard {
        title: "Source"
        DriftFolderRow { page: page; key: "path"; text: "File"; files: true }
        // The pill is off the bar then, so the page says why.
        DriftNote {
            visible: file.text.trim() === ""
            kind: "warning"
            text: file.unreadable ? "This file can't be read" : file.exists ? "This file is empty" : "There is no such file"
        }
    }
}
