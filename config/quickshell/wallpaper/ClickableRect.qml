import QtQuick

// A Rectangle that knows whether the pointer is over it, with click and
// double-click signals. From Umbriel (dhrruvsharma/shell, GPL-3.0).
Rectangle {
    id: root

    property alias hovered: mouse.containsMouse
    property alias pressed: mouse.containsPress
    property alias cursorShape: mouse.cursorShape
    property alias acceptedButtons: mouse.acceptedButtons
    signal clicked(var mouse)
    signal doubleClicked(var mouse)

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: m => root.clicked(m)
        onDoubleClicked: m => root.doubleClicked(m)
    }
}
