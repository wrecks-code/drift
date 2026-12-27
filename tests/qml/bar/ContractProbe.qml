import QtQuick
import "kit/bar"

// A built-in widget for the contract checks in shell.qml: it declares everything the slot must
// ignore or call (secondary(), activate(), quickAction()) and counts what was called; its title
// folds with BarDetail as the slot's `expanded` says.
Row {
    id: root

    property var look: ({})
    property var conf: ({})
    property bool expanded: true
    property var calls: ({ secondary: 0, activate: 0, quick: 0, refresh: 0 })
    readonly property alias detail: detail

    function count(name) {
        const c = Object.assign({}, calls);
        c[name]++;
        calls = c;
    }
    function secondary() {
        count("secondary");
    }
    function activate() {
        count("activate");
    }
    function quickAction() {
        count("quick");
    }

    readonly property Component popout: Component {
        Item {
            implicitHeight: 20
        }
    }
    readonly property var popoutActions: [{ icon: "refresh", text: "Refresh", run: () => root.count("refresh") }]

    Rectangle {
        implicitWidth: 20
        implicitHeight: 10
    }
    BarDetail {
        id: detail
        look: ({ motion: { style: "fade" } })
        expanded: root.expanded
        Rectangle {
            implicitWidth: 40
            implicitHeight: 10
        }
    }
}
