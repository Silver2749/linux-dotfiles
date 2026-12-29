import QtQuick
import qs.services
import qs.widgets

// The hub of the wallpaper picker's fan: the dial on the screen's edge the
// blades converge into. It reads the place of the blade in front ("03"),
// the source, and how many there are; a ring of ticks round it turns as
// the fan does, and a diamond on its rim points at the blade in front.
// From Umbriel (dhrruvsharma/shell, GPL-3.0).
Item {
    id: hub

    property real u: 1
    // Diameter of the dial (without the ticks).
    property real size: 92 * u
    property int number: 0
    property string total: ""
    property string label: ""
    // The ring's turn, in degrees.
    property real spin: 0
    // The way the fan faces: radians from leftward, positive down.
    property real aim: 0
    // Being dragged along the edge.
    property bool held: false
    property color accent: Theme.accent
    property color ink: Theme.text
    property color muted: Theme.subtext
    property color surface: Theme.base

    width: size + 26 * u
    height: width

    // The ticks: every fifth one longer.
    Item {
        anchors.fill: parent
        rotation: hub.spin

        Repeater {
            model: 60

            Rectangle {
                id: tick

                required property int index
                readonly property bool major: index % 5 === 0

                x: hub.width / 2 - width / 2
                y: hub.width / 2 - hub.size / 2 - 4 * hub.u - height
                width: Math.max(1, (major ? 1.6 : 1) * hub.u)
                height: (major ? 7 : 4) * hub.u
                antialiasing: true
                color: Qt.alpha(hub.ink, tick.major ? 0.7 : 0.35)
                transform: Rotation {
                    origin.x: tick.width / 2
                    origin.y: hub.width / 2 - tick.y
                    angle: tick.index * 6
                }
            }
        }
    }

    Rectangle {
        anchors.centerIn: parent
        width: hub.size
        height: width
        radius: width / 2
        color: Qt.alpha(hub.surface, 0.9)
        border.width: Math.max(1, (hub.held ? 2 : 1.2) * hub.u)
        border.color: Qt.alpha(hub.accent, hub.held ? 0.95 : 0.55)
    }

    // Points at the blade in front.
    Rectangle {
        x: hub.width / 2 - Math.cos(hub.aim) * (hub.size / 2 + 1 * hub.u) - width / 2
        y: hub.height / 2 + Math.sin(hub.aim) * (hub.size / 2 + 1 * hub.u) - height / 2
        width: 9 * hub.u
        height: width
        rotation: 45
        antialiasing: true
        color: hub.accent
    }

    Column {
        anchors.centerIn: parent
        spacing: 1 * hub.u

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: hub.number < 10 ? "0" + hub.number : String(hub.number)
            font.pixelSize: 28 * hub.u
            font.weight: Font.Bold
            color: hub.ink
        }

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: hub.label.toUpperCase()
            font.pixelSize: 7 * hub.u
            font.weight: Font.DemiBold
            font.letterSpacing: 0.6 * hub.u
            color: hub.muted
        }

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "/ " + hub.total
            font.pixelSize: 9 * hub.u
            font.weight: Font.DemiBold
            color: hub.accent
        }
    }
}
