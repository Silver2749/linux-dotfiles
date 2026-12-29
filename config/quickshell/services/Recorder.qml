pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string script: Quickshell.env("HOME") + "/.config/hypr/scripts/record.sh"
    property bool active: false
    property real startedAt: 0
    property bool owned: false
    property string pending: ""
    property real fallbackStartedAt: 0
    readonly property int elapsed: active && startedAt > 0 ? Math.max(0, Math.floor(clock.date.getTime() / 1000 - startedAt)) : 0
    readonly property string elapsedText: {
        const s = elapsed;
        const hms = [Math.floor(s / 3600), Math.floor(s / 60) % 60, s % 60].map(n => String(n).padStart(2, "0"));
        return s >= 3600 ? hms.join(":") : hms.slice(1).join(":");
    }

    function record(what) {
        if (active) {
            stop();
            return;
        }
        if (recorder.running || startDelay.running)
            return;
        pending = what;
        startDelay.restart();
    }

    function stop() {
        startDelay.stop();
        pending = "";
        if (stopper.running)
            return;
        stopper.command = [script, "stop"];
        stopper.running = true;
    }

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
        enabled: root.active
    }

    Timer {
        id: startDelay
        interval: 300
        onTriggered: {
            if (!root.pending)
                return;
            recorder.command = [root.script, root.pending];
            root.pending = "";
            recorder.running = true;
        }
    }

    Process {
        id: recorder
        stdout: SplitParser {
            onRead: line => {
                const match = /^__recorder_start (\d+)$/.exec(line);
                if (match) {
                    root.startedAt = Number(match[1]);
                    root.active = true;
                    root.owned = true;
                }
            }
        }
        onExited: {
            if (!root.owned)
                return;
            root.active = false;
            root.startedAt = 0;
            root.owned = false;
        }
    }

    Process {
        id: stopper
        onExited: code => {
            if (code === 0) {
                root.active = false;
                root.startedAt = 0;
                root.owned = false;
            }
        }
    }

    Process {
        id: fallback
        command: ["sh", "-c", "pgrep -x wf-recorder >/dev/null && stat -c %Y \"$XDG_RUNTIME_DIR/recording-path\""]
        stdout: StdioCollector {
            onStreamFinished: root.fallbackStartedAt = Number(text.trim()) || 0
        }
        onExited: code => {
            if (code === 0) {
                root.startedAt = root.fallbackStartedAt;
                root.active = true;
            } else if (!root.owned || !recorder.running) {
                root.active = false;
                root.startedAt = 0;
                root.owned = false;
            }
        }
    }

    Timer {
        interval: 10000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!fallback.running) fallback.running = true
    }
}
