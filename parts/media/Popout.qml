import QtQuick
import Quickshell.Widgets
import "../../kit/qs"
import "../../kit/motion"
import "media.js" as Med

// drift · Media's popout: the cover, title and artist of the chosen player, its position (seek),
// previous / play / next, its own volume, and below a divider the players to pick from when more
// than one runs. Host-free: the players come in as `players` (MprisPlayer or stand-ins in tests),
// the one the pill follows as `followed`, the one picked here as `picked`.
PopoutColumn {
    id: popout

    property var look: ({})
    property var players: []
    property var followed: null
    property string picked: ""
    signal pick(string key)

    readonly property string key: Med.chosen((players || []).map(p => ({ key: p.dbusName })), picked, followed ? followed.dbusName : "")
    readonly property var player: (players || []).find(p => p.dbusName === key) ?? null

    readonly property real length: player && player.lengthSupported ? player.length : 0
    property real position: 0
    function readPosition() {
        position = player && player.positionSupported ? player.position : 0;
    }
    onPlayerChanged: readPosition()
    Component.onCompleted: readPosition()
    // Mpris sends no position while a track plays: ask once a second while it plays.
    Timer {
        interval: 1000
        repeat: true
        running: !!popout.player && popout.player.isPlaying
        onTriggered: {
            popout.player.positionChanged();
            popout.readPosition();
        }
    }


    EmptyState {
        width: parent.width
        visible: !popout.player
        iconName: "music_off"
        text: "Nothing is playing"
    }

    // ---- what plays ----

    Row {
        visible: !!popout.player
        width: parent.width
        spacing: Sizes.spaceM

        ClippingRectangle {
            id: cover
            width: Sizes.iconXL * 2.5
            height: width
            radius: Sizes.radiusM
            color: Colours.card

            Image {
                id: art
                anchors.fill: parent
                source: popout.player ? (popout.player.trackArtUrl || "") : ""
                sourceSize.width: cover.width * 2
                sourceSize.height: cover.height * 2
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
            MaterialIcon {
                anchors.centerIn: parent
                visible: art.status !== Image.Ready
                name: "music_note"
                size: Sizes.iconXL
                color: Colours.textSecondary
            }
        }

        Column {
            width: parent.width - cover.width - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            spacing: Sizes.spaceXS

            PopoutText {
                objectName: "title"
                role: "body"
                width: parent.width
                maximumLineCount: 2
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
                text: popout.player ? Med.line(popout.player.trackTitle, popout.player.identity) : ""
            }
            PopoutText {
                role: "quiet"
                width: parent.width
                elide: Text.ElideRight
                visible: text !== ""
                text: popout.player ? (popout.player.trackArtist || "") : ""
            }
            PopoutText {
                role: "quiet"
                width: parent.width
                elide: Text.ElideRight
                text: popout.player ? (popout.player.identity || "") + (popout.player.isPlaying ? "" : " · Paused") : ""
            }
        }
    }

    // ---- position ----

    // Folds open when the player reports a length.
    Fold {
        open: !!popout.player && popout.length > 0
        cfg: DriftSettings.motion
        width: parent.width
        spacing: Sizes.spaceXXS

        PopoutSlider {
            objectName: "position"
            width: parent.width
            accessibleName: "Position"
            live: !!popout.player && popout.player.canSeek
            value: popout.length > 0 ? popout.position / popout.length : 0
            onMoved: v => {
                popout.player.position = Med.seekTo(v, popout.length);
                popout.position = Med.seekTo(v, popout.length);
            }
        }
        Item {
            width: parent.width
            height: elapsed.height

            PopoutText {
                id: elapsed
                role: "quiet"
                font.features: ({ "tnum": 1 })
                text: Med.trackTime(popout.position)
            }
            PopoutText {
                anchors.right: parent.right
                role: "quiet"
                font.features: ({ "tnum": 1 })
                text: Med.trackTime(popout.length)
            }
        }
    }

    // ---- controls ----

    Row {
        visible: !!popout.player
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Sizes.spaceS

        PillButton {
            iconName: "skip_previous"
            Accessible.name: "Previous"
            enabled: !!popout.player && popout.player.canGoPrevious
            onClicked: popout.player.previous()
        }
        PillButton {
            objectName: "playPause"
            iconName: popout.player && popout.player.isPlaying ? "pause" : "play_arrow"
            Accessible.name: popout.player && popout.player.isPlaying ? "Pause" : "Play"
            on: true
            width: Sizes.iconXL * 2
            enabled: !!popout.player && popout.player.canTogglePlaying
            onClicked: popout.player.togglePlaying()
        }
        PillButton {
            iconName: "skip_next"
            Accessible.name: "Next"
            enabled: !!popout.player && popout.player.canGoNext
            onClicked: popout.player.next()
        }
    }

    // ---- the player's own volume ----

    Row {
        visible: !!popout.player && popout.player.volumeSupported
        width: parent.width
        spacing: Sizes.spaceS

        MaterialIcon {
            id: volIcon
            anchors.verticalCenter: parent.verticalCenter
            name: popout.player && popout.player.volume === 0 ? "volume_off" : "volume_up"
            size: Sizes.iconM
            color: Colours.textSecondary
        }
        PopoutSlider {
            objectName: "volume"
            width: parent.width - volIcon.width - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            accessibleName: "Player volume"
            live: !!popout.player && popout.player.canControl
            value: popout.player ? Math.min(1, popout.player.volume) : 0
            onMoved: v => popout.player.volume = v
        }
    }

    // ---- the players, when more than one runs ----

    PopoutDivider {
        visible: (popout.players || []).length > 1
    }

    // A second player that starts grows in, one that ends shrinks away.
    KeyedColumn {
        width: popout.width
        source: (popout.players || []).length > 1 ? popout.players : []
        key: p => p.dbusName

        delegate: PopoutRow {
            id: prow
            required property var modelData
            width: popout.width
            text: modelData.identity
            description: {
                const p = prow.modelData;
                const t = Med.line(p.trackTitle, "");
                return (p.isPlaying ? "Playing" : "Paused") + (t ? " · " + t : "");
            }
            selected: modelData.dbusName === popout.key
            onClicked: popout.pick(modelData.dbusName)
        }
    }
}
