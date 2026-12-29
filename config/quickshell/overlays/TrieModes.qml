pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.services
import qs.widgets
import "Trie.js" as Trie

// The mode results, drawn as branches off a trunk of the typed letters.
Item {
    id: view
    property var scene
    readonly property var host: scene.host
    readonly property string input: host?.inputText ?? ""
    readonly property var items: host && !scene.appsActive ? host.results : []
    property int sel: 0

    readonly property real seedX: 72
    readonly property real step: Math.min(18, width * 0.3 / Math.max(1, input.length))
    readonly property real tipX: seedX + 30 + input.length * step

    onInputChanged: sel = 0
    onItemsChanged: {
        sel = Math.max(0, Math.min(sel, items.length - 1));
        Qt.callLater(sync);
    }
    onSelChanged: sync()
    function sync() { list.currentIndex = sel; }
    function move(by) { sel = Math.max(0, Math.min(items.length - 1, sel + by)); }

    function key(event) {
        const item = items[sel];
        const ctrl = event.modifiers & Qt.ControlModifier;
        const shift = event.modifiers & Qt.ShiftModifier;
        const clip = host.mode === "clipboard";
        event.accepted = true;
        if (event.key === Qt.Key_Escape)
            scene.clearQuery();
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            host.activate(item, shift);
        else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab)
            move(1);
        else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab)
            move(-1);
        else if (event.key === Qt.Key_PageDown)
            move(6);
        else if (event.key === Qt.Key_PageUp)
            move(-6);
        else if (clip && shift && event.key === Qt.Key_Delete) {
            if (ctrl)
                ClipboardHistory.clear();
            else
                host.deleteClip(item);
        } else if (clip && ctrl && event.key === Qt.Key_P)
            host.togglePin(item);
        else
            event.accepted = false; // normal typing and cursor keys
    }

    Rectangle {
        x: view.seedX
        y: view.scene.cy - 2
        width: view.tipX - view.seedX
        height: 4
        color: view.scene.accent
    }
    Rectangle {
        x: view.seedX - 13
        y: view.scene.cy - 13
        width: 26
        height: 26
        radius: 13
        color: view.scene.accent
    }
    Repeater {
        model: view.input.split("")
        Text {
            required property string modelData
            required property int index
            x: view.seedX + 30 + index * view.step
            y: view.scene.cy - height - 8
            text: modelData
            color: view.scene.light
            font.pixelSize: 22
            font.weight: Font.DemiBold
        }
    }

    ListView {
        id: list
        x: view.tipX + 140
        width: Math.max(200, Math.min(640, view.width - x - 40))
        height: view.height - 200
        y: view.scene.cy - height / 2
        model: view.items
        interactive: false
        cacheBuffer: 0
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: height / 2 - 28
        preferredHighlightEnd: height / 2 + 28
        highlightMoveDuration: 160

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool chosen: index === view.sel
            width: list.width
            height: 56

            Shape {
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: row.chosen ? view.scene.accent : view.scene.alpha(view.scene.accent, 0.35)
                    strokeWidth: row.chosen ? 3 : 1.5
                    fillColor: "transparent"
                    PathSvg {
                        path: Trie.branch("organic", -140, list.height / 2 - (row.y - list.contentY), 0, row.height / 2)
                    }
                }
            }
            Text {
                id: mark
                x: 10
                width: 36
                anchors.verticalCenter: parent.verticalCenter
                visible: !!row.modelData.emoji
                text: row.modelData.emoji ?? ""
                font.pixelSize: 28
            }
            Icon {
                anchors.centerIn: mark
                visible: !row.modelData.emoji && !row.modelData.thumb
                name: row.modelData.symbol ?? ""
                color: row.chosen ? view.scene.accent : view.scene.light
                size: 24
            }
            Image {
                anchors.centerIn: mark
                width: 44
                height: 36
                source: row.modelData.thumb ?? ""
                sourceSize.width: 88
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
            }
            Column {
                x: 58
                width: parent.width - x
                anchors.verticalCenter: parent.verticalCenter
                Text {
                    width: parent.width
                    text: String(row.modelData.title).replace(/\s+/g, " ")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: row.chosen ? view.scene.accent : view.scene.light
                    font.pixelSize: row.chosen ? 19 : 16
                }
                Text {
                    width: parent.width
                    visible: row.chosen && text !== ""
                    text: row.modelData.subtitle ?? ""
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    color: view.scene.alpha(view.scene.light, 0.55)
                    font.pixelSize: 12
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: view.host.activate(row.modelData, false)
            }
        }
    }

    Text {
        x: 40
        y: 28
        text: (view.host?.modeInfo?.hint ?? "") + (view.items.length ? "" : "   ·   nothing yet")
        color: view.scene.accent
        font.pixelSize: 16
    }
    Text {
        x: 40
        y: view.height - height - 26
        text: "↑ ↓  choose    ↵  select    esc  back to apps"
        color: view.scene.alpha(view.scene.light, 0.45)
        font.pixelSize: 12
    }
}
