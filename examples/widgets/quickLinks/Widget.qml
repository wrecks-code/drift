import QtQuick
import qs.kit.bar
import qs.kit.motion
import qs.kit.qs

// Without a link there is nothing to show: `shown: false` takes the pill off the bar.
DriftReveal {
    id: root

    // Handed in by the bar once the widget is loaded, so each has a value to start with.
    property var look: ({})
    property var conf: ({})
    property var bar: null

    // "Arch Wiki https://wiki.archlinux.org": the last word is the address, the rest its name.
    readonly property var links: (conf.links ?? []).map(entry => {
        const words = entry.trim().split(/\s+/);
        const last = words.pop();
        const address = last.includes("://") ? last : "https://" + last;
        const site = address.replace(/^https?:\/\//, "").replace(/\/$/, "");
        return { name: words.join(" ") || site, site: words.length > 0 ? site : "", address: address };
    })

    shown: links.length > 0
    cfg: look.motion ?? ({})

    // The bar closes the popout, then starts the program outside its own service.
    function open(link) {
        bar?.launch(["xdg-open", link.address], link.name);
    }

    readonly property Component popout: Component {
        PopoutColumn {
            Column {
                visible: root.links.length > 0
                width: parent.width

                Repeater {
                    model: root.links

                    PopoutRow {
                        required property var modelData
                        iconName: "link"
                        text: modelData.name
                        description: modelData.site
                        onClicked: root.open(modelData)
                    }
                }
            }
            EmptyState {
                visible: root.links.length === 0
                width: parent.width
                iconName: "link_off"
                text: "No links"
            }
            PopoutFooter {
                PillButton {
                    visible: root.links.length > 1
                    text: "Open all"
                    onClicked: root.links.forEach(root.open)
                }
            }
        }
    }

    BarIcon {
        look: root.look
        name: "link"
    }
}
