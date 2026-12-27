import QtQuick
import qs.kit

DriftPage {
    id: page

    DriftCard {
        title: "In the popout"
        DriftList { page: page; key: "links"; text: "Links"; description: "A name, a space and the address"; placeholderText: "Arch Wiki https://wiki.archlinux.org" }
    }
}
