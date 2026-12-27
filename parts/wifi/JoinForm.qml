import QtQuick
import "../../kit"
import "../../kit/qs"
import "../../kit/motion"
import "../../kit/services/network.js" as N

// What joining a new network asks, under its row: a WPA personal network's password, an
// enterprise network's user name and password (method and server check under "More"). `named`
// (the "Join another network" row): the network's name and its security come first.
// Filled in, it sends `submitted(values)`: N.joinValues, plus ssid and security when named.
// One form for drift · Network and Quick Settings' Wi-Fi page: `popout` takes the popout's
// controls (Segments for a choice, Join and Cancel as buttons, More as a button) and `fieldWidth`
// for its text boxes; without it, the settings page's (button groups, icon buttons).
Fold {
    id: form

    // "psk" or "eap": what a scanned network's row asks (unused when named).
    property string kind: ""
    property bool named: false
    // The network's name, for screen readers.
    property string subject: ""
    // A line under the fields: joining, or why it didn't work.
    property string status: ""
    signal submitted(var values)
    signal canceled

    // In a popout (Quick Settings) rather than on a settings page, and the text boxes' width.
    property bool popout: false
    // size-exempt: the form's field width
    property real fieldWidth: 280
    // The named form's security: "open", "psk" or "eap".
    property string security: "psk"
    readonly property string asks: named ? security : kind
    readonly property bool eap: asks === "eap"
    // The enterprise choices, back to the defaults whenever the form opens.
    property bool more: false
    property string method: "peap"
    property string ca: "system"
    readonly property var values: named ? Object.assign(N.joinValues(user.text, pass.text, method, ca, caCert.text, domain.text), {
        ssid: ssid.text,
        security: security
    }) : N.joinValues(user.text, pass.text, method, ca, caCert.text, domain.text)
    readonly property bool ready: named ? N.hiddenReady(values) : N.joinReady(kind, values)

    function submit() {
        if (ready)
            submitted(values);
    }

    cfg: Ui.motion
    spacing: popout ? Sizes.spaceSM : Ui.spaceS
    // Empty and back to the defaults whenever it opens; while it folds away it keeps what it shows.
    onOpenChanged: if (open) {
        ssid.text = user.text = pass.text = caCert.text = domain.text = "";
        security = "psk";
        more = false;
        method = "peap";
        ca = "system";
    }

    Field {
        id: ssid
        visible: form.named
        hint: "Network name"
        focus: form.open && form.named
        onAccepted: (form.eap ? user : pass).forceActiveFocus()
        accessibleName: "Network name"
    }
    Choice {
        visible: form.named
        options: [["open", "Open"], ["psk", "Password"], ["eap", "Enterprise"]]
        current: form.security
        onPicked: key => form.security = key
    }
    Field {
        id: user
        visible: form.eap
        hint: "User name"
        focus: form.open && form.eap && !form.named
        onAccepted: pass.forceActiveFocus()
        accessibleName: "User name for " + form.subject
    }
    Row {
        spacing: form.popout ? Sizes.spaceSM : Ui.spaceS
        Field {
            id: pass
            visible: form.asks !== "open"
            width: form.popout ? form.fieldWidth - join.width - cancel.width - 2 * parent.spacing : form.fieldWidth
            secret: true
            hint: "Password"
            focus: form.open && !form.eap && !form.named
            onAccepted: form.submit()
            accessibleName: "Password for " + form.subject
        }
        DriftIconButton {
            visible: !form.popout
            iconName: "login"
            text: "Join"
            enabled: form.ready
            anchors.verticalCenter: parent.verticalCenter
            onClicked: form.submit()
        }
        DriftIconButton {
            visible: !form.popout
            iconName: "close"
            text: "Cancel"
            anchors.verticalCenter: parent.verticalCenter
            onClicked: form.canceled()
        }
        PillButton {
            id: join
            visible: form.popout
            anchors.verticalCenter: parent.verticalCenter
            text: "Join"
            on: true
            enabled: form.ready
            onClicked: form.submit()
        }
        PillButton {
            id: cancel
            visible: form.popout
            anchors.verticalCenter: parent.verticalCenter
            text: "Cancel"
            onClicked: form.canceled()
        }
    }
    PillButton {
        visible: form.popout && form.eap
        text: form.more ? "Less" : "More"
        size: "s"
        textSize: Sizes.textS
        onClicked: form.more = !form.more
    }
    Row {
        visible: !form.popout && form.eap
        spacing: Ui.spaceXS
        DriftIcon {
            name: form.more ? "expand_less" : "expand_more"
            size: Ui.iconL
            color: Ui.surfaceVariantText
            anchors.verticalCenter: parent.verticalCenter
        }
        DriftLabel {
            text: "More"
            color: Ui.surfaceVariantText
        }
        TapHandler {
            onTapped: form.more = !form.more
        }
        HoverHandler {
            cursorShape: Qt.PointingHandCursor
        }
    }
    Column {
        visible: form.eap && form.more
        spacing: form.popout ? Sizes.spaceSM : Ui.spaceS

        Quiet {
            text: "Method"
        }
        Choice {
            options: [["peap", "PEAP"], ["ttls", "TTLS"]]
            current: form.method
            onPicked: key => form.method = key
        }
        Quiet {
            text: "Check the server with"
        }
        // Short words: the three share a popout's row.
        Choice {
            options: [["system", "System"], ["file", "A file"], ["none", "Don't check"]]
            current: form.ca
            onPicked: key => form.ca = key
        }
        Field {
            id: caCert
            visible: form.ca === "file"
            hint: "Certificate file, e.g. /etc/ssl/certs/uni.pem"
            accessibleName: "CA certificate file"
        }
        Field {
            id: domain
            visible: form.ca !== "none"
            hint: "Server domain (optional), e.g. radius.example.org"
            accessibleName: "Server domain"
        }
    }
    Row {
        visible: form.eap && form.ca === "none"
        spacing: form.popout ? Sizes.spaceSM : Ui.spaceXS
        MaterialIcon {
            id: warn
            name: "warning"
            size: form.popout ? Sizes.iconS : Ui.iconL
            color: form.popout ? Colours.text : Ui.error
            anchors.verticalCenter: parent.verticalCenter
        }
        Quiet {
            width: form.popout ? form.fieldWidth - warn.width - parent.spacing : 320
            color: form.popout ? Colours.textSecondary : Ui.surfaceText
            text: N.serverCheckLine(form.ca)
        }
    }
    Quiet {
        visible: form.status !== ""
        width: form.popout ? form.fieldWidth : 320
        text: form.status
    }

    // A quiet line of the form: a label over a choice, the server check's warning, the status.
    component Quiet: Text {
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: form.popout ? Colours.textSecondary : Ui.surfaceVariantText
        font.family: form.popout ? DriftSettings.font : Ui.fontFamily
        font.pixelSize: form.popout ? Sizes.textS : Ui.textM
        renderType: form.popout ? Text.QtRendering : Text.NativeRendering
    }
    // A choice of two or three: Segments in a popout (KIT.md), a button group on a settings page.
    // `options` is a list of [key, label].
    component Choice: Loader {
        id: choice
        property var options: []
        property string current: ""
        signal picked(string key)

        width: form.popout ? form.fieldWidth : implicitWidth
        sourceComponent: form.popout ? segments : group

        Component {
            id: segments
            Segments {
                width: choice.width
                model: choice.options.map(o => ({ key: o[0], label: o[1] }))
                current: choice.current
                onPicked: key => choice.picked(key)
            }
        }
        Component {
            id: group
            DriftButtonGroup {
                size: "s"
                model: choice.options.map(o => o[1])
                currentIndex: Math.max(0, choice.options.findIndex(o => o[0] === choice.current))
                onSelectionChanged: (index, selected) => {
                    if (selected)
                        choice.picked(choice.options[index][0]);
                }
            }
        }
    }

    // A text box of the form.
    component Field: DriftInput {
        property string hint: ""
        property bool secret: false

        width: form.fieldWidth
        kind: secret ? "secret" : "plain"
        placeholderText: hint
        onKeyPressed: ev => {
            if (ev.key === Qt.Key_Escape) {
                form.canceled();
                ev.accepted = true;
            }
        }
    }
}
