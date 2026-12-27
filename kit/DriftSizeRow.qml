import QtQuick

// The Size row of a surface: Small, Normal, Large under the key `size`. A page writes
// `DriftSizeRow { page: page; key: "size" }` (the key stays at the call, so a page says what it
// stores) and may give a description of what grows.
DriftSegments {
    text: "Size"
    options: [{ label: "Small", value: "small" }, { label: "Normal", value: "normal" }, { label: "Large", value: "large" }]
}
