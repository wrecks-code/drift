import QtQuick

// The root of a bar popout's content: as wide as the card gives it (the widget's
// `popoutWidth`, Sizes.popoutNarrow / popoutNormal / popoutWide), its sections one
// Sizes.popoutSection apart. The card pads every side (Sizes.popoutPad), so no padding of its own.
//   PopoutColumn {
//       PopoutRow { ... }
//       Item { ... }
//   }
Column {
    width: parent ? parent.width : Sizes.popoutNormal
    spacing: Sizes.popoutSection
}
