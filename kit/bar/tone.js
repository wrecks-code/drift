.pragma library
.import "../qs/look.js" as L

// The tones of text and icons in a bar pill (docs/WIDGETS.md, "Text and icons in the pill"). BarText,
// BarIcon takes a `tone`; a drawn icon (Canvas) takes `litColor: Tone.color(look, tone)`.
//   normal     the pill's text: everything that is not one of the two below
//   quiet      a part that only qualifies the value beside it: a unit, the label before a number,
//              the title beside a countdown, a number held after it dropped below its line
//   attention  something needs the user now: a meeting now or near, overtime, low battery, news
//              that needs a step
// The time's weight (`clock`) is the one exception to the weight.
var tones = ["normal", "quiet", "attention"];

function color(look, tone) {
    look = look || {};
    if (tone === "attention")
        return look.primary !== undefined ? look.primary : L.defaults.primary;
    if (tone === "quiet")
        return look.surfaceVariantText !== undefined ? look.surfaceVariantText : L.defaults.surfaceVariantText;
    return look.textColor !== undefined ? look.textColor : L.defaults.textColor;
}

// The cue attention has besides its colour: BarText and BarIcon draw a 2 px line under it.
function marked(tone) {
    return tone === "attention";
}

// 600 = Font.DemiBold (a library script has no Font).
function weight(look, tone, clock) {
    if (clock || tone === "attention")
        return 600;
    look = look || {};
    return look.fontWeight !== undefined ? look.fontWeight : L.defaults.fontWeight;
}
