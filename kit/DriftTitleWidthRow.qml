import QtQuick

// "Widest title" of a bar widget that shows a title: how wide its title may grow in the
// full form before it ends in …, scaled with the bar's size. `DriftTitleWidthRow { page: page;
// key: "titleWidth" }`.
DriftSlider {
    text: "Widest title"
    description: "Longer titles end in …; grows with the bar's size"
    minimum: 80
    maximum: 1200
    step: 20
    unit: "px"
}
