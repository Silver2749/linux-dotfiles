

import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.widgets

DesktopWidgetContent {
    id: root

    property string clockStyle: "cyberpunk"

    readonly property bool clock24: TimeDate.use24h
    readonly property var zones: (Settings.datetime.worldClocks ?? []).slice(0, sizeClass === "large" ? 4 : 3)

    readonly property string hourText: Qt.formatTime(clock.date, clock24 ? "HH" : "h")
    readonly property string minuteText: Qt.formatTime(clock.date, "mm")
    readonly property string timeText: Qt.formatTime(clock.date, clock24 ? "HH:mm" : "h:mm AP")
    readonly property string dateText: Qt.formatDate(clock.date, "dddd d MMMM")
    readonly property real scaleFactor: Math.max(0.65, Math.min(1.4, Math.min(width / 300, height / 180)))

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
        enabled: root.live
    }

    component Hand: Item {
        property real length: 0.3
        property real thickness: 4
        property color tint: Theme.text
        property real angle: 0
        property real diameter: 160

        anchors.fill: parent
        rotation: angle

        Rectangle {
            x: (parent.width - width) / 2
            y: parent.height / 2 - height + thickness
            width: thickness
            height: diameter * length + thickness
            radius: thickness / 2
            color: tint
            antialiasing: true
        }
    }

    component Dial: Item {
        id: dial

        property real diameter: 160
        readonly property date now: clock.date

        width: diameter
        height: diameter

        
        Repeater {
            model: 12

            Item {
                required property int index
                anchors.fill: parent
                rotation: index * 30

                Rectangle {
                    x: (parent.width - width) / 2
                    y: dial.diameter * 0.06
                    width: index % 3 === 0 ? 3 : 2
                    height: index % 3 === 0 ? dial.diameter * 0.08 : dial.diameter * 0.045
                    radius: width / 2
                    color: index % 3 === 0 ? Theme.text : Theme.overlay
                }
            }
        }

        Hand {
            diameter: dial.diameter
            length: 0.26
            thickness: Math.max(4, dial.diameter * 0.035)
            angle: (dial.now.getHours() % 12) * 30 + dial.now.getMinutes() * 0.5
        }

        Hand {
            diameter: dial.diameter
            length: 0.38
            thickness: Math.max(3, dial.diameter * 0.025)
            angle: dial.now.getMinutes() * 6 + dial.now.getSeconds() * 0.1
        }

        Hand {
            diameter: dial.diameter
            length: 0.42
            thickness: 2
            tint: Theme.accent
            angle: dial.now.getSeconds() * 6
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.max(8, dial.diameter * 0.06)
            height: width
            radius: width / 2
            color: Theme.accent
        }
    }

    // Small widget: retain the original analog clock.
    Dial {
        visible: root.sizeClass === "small"
        anchors.centerIn: parent
        diameter: Math.max(40, Math.min(root.width, root.height) - 28)
    }

    // Medium widget.
    ColumnLayout {
        visible: root.sizeClass === "medium"
        anchors.fill: parent
        anchors.margins: 22
        spacing: 8

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Loader {
                anchors.centerIn: parent
                sourceComponent: root.digitalStyle
            }
        }

        RowLayout {
            visible: root.zones.length > 0
            Layout.fillWidth: true
            spacing: 16

            Repeater {
                model: root.zones

                ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 0

                    Label {
                        Layout.fillWidth: true
                        text: modelData.label || TimeDate.city(modelData.zone)
                        color: Theme.subtext
                        font.pixelSize: Theme.fontSize - 2
                        elide: Text.ElideRight
                    }

                    Label {
                        text: TimeDate.timeIn(modelData.zone, clock.date)
                        font.weight: Font.DemiBold
                    }
                }
            }
        }
    }

    // Large widget.
    ColumnLayout {
        visible: root.sizeClass === "large"
        anchors.fill: parent
        anchors.margins: 24
        spacing: 12

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Loader {
                anchors.centerIn: parent
                sourceComponent: root.digitalStyle
            }
        }

        RowLayout {
            visible: root.zones.length > 0
            Layout.alignment: Qt.AlignHCenter
            spacing: 18

            Repeater {
                model: root.zones

                Label {
                    required property var modelData
                    text: (modelData.label || TimeDate.city(modelData.zone))
                          + "  " + TimeDate.timeIn(modelData.zone, clock.date)
                    color: Theme.subtext
                    font.pixelSize: Theme.fontSize - 1
                }
            }
        }
    }

    // Select the requested digital style.
    readonly property Component digitalStyle: {
        switch (root.clockStyle) {
        case "cyberpunk": return cyberpunkStyle
        case "minimal": return minimalStyle
        case "kanji": return kanjiStyle
        case "neon": return neonStyle
        default: return iosStyle
        }
    }

    // iOS classic.
    Component {
        id: iosStyle

        Column {
            anchors.centerIn: parent
            spacing: root.height * 0.005

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.locale("en_US").name === ""
                      ? root.dateText
                      : root.dateText.charAt(0).toUpperCase() + root.dateText.slice(1)
                color: Theme.accent
                font.family: Theme.displayFont
                font.pixelSize: Math.max(12, root.height * 0.075)
                font.weight: Font.Medium
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.hourText + ":" + root.minuteText
                color: Theme.accent
                font.family: Theme.displayFont
                font.pixelSize: Math.max(28, root.height * 0.28)
                font.weight: Font.Black
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 20
            }
        }
    }

    // Cyberpunk digital.
    Component {
        id: cyberpunkStyle

        Column {
            anchors.centerIn: parent
            spacing: root.height * 0.008

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "// SYS.TIME // "
                      + Qt.formatDate(clock.date, "yyyy.MM.dd")
                      + " //"
                color: Theme.subtext
                font.family: "DotMatrix Sans"
                font.pixelSize: Math.max(10, root.height * 0.045)
                font.weight: Font.Bold
                font.letterSpacing: 1
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "[ " + root.hourText + ":" + root.minuteText + " ]"
                color: Theme.accent
                font.family: "Mono"
                font.pixelSize: Math.max(28, root.height * 0.26)
                font.weight: Font.Bold
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 20
            }
        }
    }

    // Minimalist clean.
    Component {
        id: minimalStyle

        Column {
            anchors.centerIn: parent
            spacing: root.height * 0.004

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.hourText + " : " + root.minuteText
                color: Theme.text
                font.family: Theme.displayFont
                font.pixelSize: Math.max(28, root.height * 0.27)
                font.weight: Font.ExtraLight
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 20
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDate(clock.date, "d MMMM yyyy").toUpperCase()
                color: Theme.accent
                font.family: Theme.displayFont
                font.pixelSize: Math.max(10, root.height * 0.04)
                font.weight: Font.Light
                font.letterSpacing: 1
            }
        }
    }

    // Kanji.
    Component {
        id: kanjiStyle

        Column {
            anchors.centerIn: parent
            spacing: root.height * 0.006

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "令和 • " + Qt.formatDate(clock.date, "M月d日 (ddd)")
                color: Theme.subtext
                font.pixelSize: Math.max(12, root.height * 0.06)
                font.weight: Font.Bold
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.hourText + ":" + root.minuteText
                color: Theme.accent
                font.family: Theme.displayFont
                font.pixelSize: Math.max(28, root.height * 0.28)
                font.weight: Font.ExtraBold
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 20
            }
        }
    }

    // Neon synthwave.
    Component {
        id: neonStyle

        Column {
            anchors.centerIn: parent
            spacing: root.height * 0.006

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "✦ " + Qt.formatDate(clock.date, "dddd").toUpperCase() + " ✦"
                color: Theme.accent
                font.family: Theme.displayFont
                font.pixelSize: Math.max(11, root.height * 0.05)
                font.weight: Font.Bold
                font.letterSpacing: 2
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.hourText + ":" + root.minuteText
                color: Theme.text
                font.family: Theme.displayFont
                font.pixelSize: Math.max(28, root.height * 0.29)
                font.weight: Font.Black
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 20
            }
        }
    }
}

