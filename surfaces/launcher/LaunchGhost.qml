import QtQuick
import Quickshell
import Quickshell.Widgets
import "kit/motion"
import "kit/qs"
import "kit/motion/motion.js" as M

// Launch animation for a picked result row: a copy of its icon, placed exactly over the row's
// icon, outside the panel so it doesn't fade with it. `l` = the launcher.
Item {
    required property var l
    // The result rows (ResultList.rows): the picked one's icon and texts are copied.
    required property var rows

    id: ghost
    z: 10
    visible: l.launchingId.startsWith("row:")
    property real base: 1
    opacity: pulse.o
    // The row stays as its own pill in the launcher's panel colour (no selection
    // tint, no selection bar) while icon and title play the launch.
    Rectangle {
        anchors.fill: parent
        // The row's own corners (ListRow: radiusM), so nothing changes shape when it starts.
        radius: Sizes.radiusM * l.s
        color: l.panel
        scale: 1 + (pulse.s - 1) * 0.04
        layer.enabled: Config.shadow
        layer.effect: DriftShadow {}
    }
    Item {
        id: ghostSlot
        AppIcon {
            id: ghostIcon
            anchors.centerIn: parent
            size: Sizes.appIconL * l.s * Config.zoom
            scale: ghost.base * pulse.s
            fontFamily: l.font
        }
    }
    // Title and subtitle: a gentle share of the pulse, moving right as the icon
    // grows so they never overlap.
    Text {
        id: ghostTitle
        textFormat: Text.PlainText
        property real baseX: 0
        property real baseScale: 1
        x: baseX + (pulse.s - 1) * ghostSlot.width * ghost.base / 2
        transformOrigin: Item.Left
        scale: baseScale * (1 + (pulse.s - 1) * 0.15)
        elide: Text.ElideRight
        color: Colours.text
        font.family: l.font
        font.pixelSize: Sizes.textL * l.s
        font.weight: Font.DemiBold
    }
    Text {
        id: ghostSub
        textFormat: Text.PlainText
        property real baseX: 0
        x: baseX + (pulse.s - 1) * ghostSlot.width * ghost.base / 2
        elide: Text.ElideMiddle
        color: Colours.textSecondary
        font.family: l.font
        font.pixelSize: Sizes.textS * l.s
    }
    LaunchPulse {
        id: pulse
        cfg: Config.motion
        onDone: l.launchDone()
    }
    Connections {
        target: ghost.l
        function onLaunchRow(i) {
            pulse.reset();
            const r = ghost.rows.itemAt(i);
            if (!r) {
                l.launchDone();
                return;
            }
            const row = r.rowItem;
            const p = row.mapToItem(ghost.parent, 0, 0);
            ghost.x = p.x;
            ghost.y = p.y;
            ghost.width = row.width;
            ghost.height = row.height;
            const ic = r.iconItem;
            const ip = ic.mapToItem(ghost, 0, 0);
            ghostSlot.x = ip.x;
            ghostSlot.y = ip.y;
            ghostSlot.width = ic.width;
            ghostSlot.height = ic.height;
            const su = r.descriptionItem;
            const sp = su.parent.mapToItem(ghost, su.x, su.y);
            ghostSub.visible = su.visible;
            ghostSub.text = su.text;
            ghostSub.width = su.width;
            ghostSub.baseX = sp.x;
            ghostSub.y = sp.y;
            const ti = r.textItem;
            const tp = ti.parent.mapToItem(ghost, ti.x, ti.y);
            ghostTitle.text = ti.text;
            ghostTitle.width = ti.width;
            ghostTitle.baseScale = ti.scale;
            ghostTitle.baseX = tp.x;
            ghostTitle.y = tp.y;
            ghostIcon.glyph = r.modelData.glyph ?? "";
            ghostIcon.name = r.modelData.name ?? "";
            ghostIcon.source = r.modelData.glyph ? "" : IconFiles.path(r.modelData.icon);
            ghost.base = r.zf / Config.zoom;
            pulse.start();
        }
    }
}
