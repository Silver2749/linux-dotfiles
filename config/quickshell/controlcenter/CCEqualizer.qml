pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.widgets

CCCard {
    id: root
    property var cc

    implicitHeight: body.implicitHeight + 2 * padding

    component Chip: Rectangle {
        id: chip
        property string text
        property bool chosen: false
        signal picked()
        implicitHeight: 28
        implicitWidth: chipLabel.implicitWidth + 20
        radius: 14
        color: chosen ? Qt.alpha(Theme.accent, 0.3) : Theme.glassFill(2, chipMouse.containsMouse)

        Label {
            id: chipLabel
            anchors.centerIn: parent
            text: chip.text
        }
        MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.picked()
        }
    }

    ColumnLayout {
        id: body
        x: root.padding
        y: root.padding
        width: root.width - 2 * root.padding
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                text: "Equalizer"
                font.bold: true
            }
            Chip {
                text: !Equalizer.node ? "Not running" : Equalizer.active ? "On" : "Off"
                chosen: Equalizer.active
                onPicked: Equalizer.toggle()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            opacity: Equalizer.active ? 1 : 0.5

            Repeater {
                model: 10

                ColumnLayout {
                    id: band
                    required property int index
                    readonly property real gain: Equalizer.gains[index]
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    spacing: 6

                    Item {
                        id: track
                        Layout.fillWidth: true
                        implicitHeight: 120
                        readonly property real knobY: (1 - (band.gain + 12) / 24) * height

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 4
                            height: parent.height
                            radius: 2
                            color: Qt.alpha(Theme.text, 0.15)
                        }
                        // Fills from the 0 dB line towards the knob.
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 4
                            y: Math.min(track.knobY, track.height / 2)
                            height: Math.abs(track.knobY - track.height / 2)
                            color: Theme.accent
                        }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: track.knobY - height / 2
                            width: 14
                            height: 14
                            radius: 7
                            color: Theme.accent
                        }
                        MouseArea {
                            anchors.fill: parent
                            preventStealing: true
                            cursorShape: Qt.PointingHandCursor
                            function set(y) {
                                Equalizer.setBand(band.index, (1 - y / height) * 24 - 12);
                            }
                            onPressed: mouse => set(mouse.y)
                            onPositionChanged: mouse => set(mouse.y)
                            onDoubleClicked: Equalizer.setBand(band.index, 0)
                        }
                    }

                    Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: Equalizer.labels[band.index]
                        color: Theme.overlay
                        font.pixelSize: Theme.fontSize - 3
                    }
                }
            }
        }

        RowLayout {
            spacing: 6
            Repeater {
                model: Object.keys(Equalizer.presets)

                Chip {
                    required property string modelData
                    text: modelData
                    chosen: String(Equalizer.gains) === String(Equalizer.presets[modelData])
                    onPicked: Equalizer.setAll(Equalizer.presets[modelData])
                }
            }
        }
    }
}
