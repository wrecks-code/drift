.pragma library
// The dock's window size, the one formula for the dock and the launcher (both import it through
// their parts link): the launcher keeps its result list clear of the dock's hover zone.

const indicatorHeight = 14;
const tooltipHeight = 56;

// Fixed values the dock used to have as settings.
const bottomGap = 10;       // distance from the screen edge, px
const triggerWidth = 0.45;  // reveal zone: middle part of the edge, as a share of the monitor width
const triggerHeight = 20;   // reveal zone height, px (tiled windows end 12 px above the edge)

// Space between icons: 14 px at the default size 128.
function itemSpacing(iconSize) {
    return Math.round(iconSize * 0.11);
}

// The room the dock's window needs beside its row, so the row can grow sideways while magnified
// (magnification as a factor).
function sideRoom(iconSize, magnification) {
    return iconSize * (magnification - 1) * 3 + 32;
}

// The dock's window width for `count` apps at `iconSize`.
function winWidth(count, iconSize, magnification) {
    const base = Math.max(count, 1) * (iconSize + itemSpacing(iconSize));
    return Math.max(300, Math.ceil(base + sideRoom(iconSize, magnification)));
}

// Space kept free at each side of the screen, px.
const screenMargin = 24;
const minIconSize = 24;
// The largest icon size the dock uses, whatever the setting says (from about 180 px the dock
// crashed in QIcon::pixmap while the slider was dragged). The slider ends here too.
const maxIconSize = 160;
// The largest icon picture the dock asks for, in logical px: larger icons (the magnified one) are
// drawn from this picture scaled up. Icon themes ship at most 256 px files.
const maxIconSource = 256;

// The size of the icon picture to ask for when the icon is drawn `size` px large.
function iconSource(size) {
    return Math.max(1, Math.min(Math.ceil(size), maxIconSource));
}

// The icon size the dock uses on a screen `screenWidth` wide: the setting (at most maxIconSize), or smaller so that
// `count` apps fit the screen less a margin at each side. 0 or no width: the setting.
function fitIconSize(iconSize, count, screenWidth, magnification) {
    iconSize = Math.min(iconSize, maxIconSize);
    if (!(screenWidth > 0))
        return iconSize;
    let s = iconSize;
    while (s > minIconSize && winWidth(count, s, magnification) > screenWidth - 2 * screenMargin)
        s--;
    return s;
}

// Outline of the focused app (running indicator "Outline"): its width as a share of the icon size,
// per step of the setting. "normal" is 3%, about 4 px at 128. A running app without the focus gets
// half that width (`runningRim`).
const outlineShare = { thin: 0.015, normal: 0.03, thick: 0.05 };

function outlineRim(iconSize, step) {
    return iconSize * (outlineShare[step] ?? outlineShare.normal);
}

function runningRim(iconSize, step) {
    return outlineRim(iconSize, step) / 2;
}

// The room the shown dock takes at the bottom of its monitor, px: an unmagnified icon, its indicator
// and the gap to the edge (bottom popups sit above it). `iconSize` is the setting, capped.
function room(iconSize) {
    return Math.min(iconSize, maxIconSize) + indicatorHeight + bottomGap;
}

// The surfaces told when the dock comes up or goes on a monitor (`<appid>:dock-up-<monitor>`,
// `dock-down-<monitor>`; parts/dock/DockRoom.qml listens).
const roomListeners = ["driftosd", "driftnotifications"];

// Magnified icon + indicator + tooltip + gap to the screen edge; magnification as a factor.
function winHeight(iconSize, magnification) {
    return Math.ceil(iconSize * magnification + indicatorHeight + tooltipHeight + bottomGap + 8);
}
