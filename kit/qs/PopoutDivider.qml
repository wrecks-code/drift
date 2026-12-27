import QtQuick

// The line between two parts of a popout: the full width it is given, the one line colour.
Rectangle {
    width: parent ? parent.width : 0
    implicitHeight: 1
    height: 1
    color: Colours.line
}
