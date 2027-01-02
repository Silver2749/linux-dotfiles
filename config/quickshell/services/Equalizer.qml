pragma Singleton

import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick

Singleton {
    id: root

    readonly property var labels: ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    readonly property var presets: ({
        "Flat": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        "Bass": [6, 5, 4, 2, 0, 0, 0, 0, 0, 0],
        "Vocal": [-2, -2, -1, 1, 3, 4, 3, 2, 0, -1],
        "Treble": [0, 0, 0, 0, 0, 1, 2, 4, 5, 5]
    })
    property var gains: presets.Flat

    readonly property var node: Pipewire.nodes.values.find(n => n.name === "effect_input.eq") ?? null
    readonly property bool active: node !== null && Pipewire.defaultAudioSink?.name === "effect_input.eq"
    property var previous: null

    function toggle() {
        if (!node)
            return;
        if (active) {
            const back = previous ?? Pipewire.nodes.values.find(n => n.isSink && !n.isStream && n.audio && n !== node);
            if (back)
                Pipewire.preferredDefaultAudioSink = back;
        } else {
            previous = Pipewire.defaultAudioSink;
            Pipewire.preferredDefaultAudioSink = node;
            apply.restart();
        }
    }

    function setBand(i, value) {
        const next = gains.slice();
        next[i] = Math.round(Math.max(-12, Math.min(12, value)) * 2) / 2;
        setAll(next);
    }

    function setAll(values) {
        gains = values.slice();
        store.gains = gains;
        if (!apply.running)
            apply.start();
    }

    onNodeChanged: if (node) apply.restart()

    // At most one update every 60 ms while dragging.
    Timer {
        id: apply
        interval: 60
        onTriggered: {
            const params = root.gains.map((g, i) => '"b' + i + ':Gain" ' + g.toFixed(1)).join(" ");
            Quickshell.execDetached(["pw-cli", "set-param", "effect_input.eq", "Props", "{ params = [ " + params + " ] }"]);
        }
    }

    FileView {
        path: Quickshell.statePath("equalizer.json")
        blockLoading: true
        printErrors: false
        onLoaded: if (store.gains.length === 10) root.gains = store.gains.slice()
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: store
            property var gains: []
        }
    }
}
