import QtQuick
import "qs"

// The shared tooltip (kit/qs/Tip.qml) placed for a settings page: above its parent while `shown`,
// below it without room above, and never past the window's edges. It moves to the window's root
// item: no clipping list or later row covers it.
Tip {
    id: tip

    property Item owner: null

    function place() {
        // Its first parent, kept: place() moves the tip away from it.
        owner = owner ?? parent;
        let top = owner;
        while (top.parent)
            top = top.parent;
        parent = top;
        const at = owner.mapToItem(top, 0, 0);
        const over = at.y - height - Ui.spaceXS;
        above = over >= 0;
        x = Math.max(0, Math.floor(Math.min(top.width - width, at.x + (owner.width - width) / 2)));
        y = Math.round(above ? over : at.y + owner.height + Ui.spaceXS);
    }
    onShownChanged: if (shown)
        place()
    onWidthChanged: if (shown)
        place()

    z: 1000
}
