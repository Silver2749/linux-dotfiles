import QtQuick
import qs.services
import qs.widgets

DesktopWidgetContent {
    id: root

    readonly property var player: Media.active
    readonly property bool hasMedia: player !== null
    readonly property bool mediaPlaying: player?.isPlaying ?? false
    readonly property bool playing: live && Cava.active && Cava.levels.length > 0
    readonly property var levels: live ? Cava.grouped(count) : []

    readonly property real trackLength: Math.max(0, Number(player?.length ?? 0))
    readonly property real progress: trackLength > 0 ? Math.max(0, Math.min(1, elapsed / trackLength)) : 0
    readonly property string titleText: {
        const title = String(player?.trackTitle ?? "").trim();
        if (title.length > 0)
            return title;
        const identity = String(player?.identity ?? "").trim();
        return identity.length > 0 ? identity : "Now Playing";
    }
    readonly property string artistText: String(player?.trackArtist ?? "").trim()
    readonly property string stateText: root.mediaPlaying ? "NOW PLAYING" : "PAUSED"

    // Layout modes: roomy = 4x4 / 4x3 / 3x3, mini = 2x2, short = 2x1 / 4x1.
    readonly property bool roomy: width >= 300 && height >= 300
    readonly property bool mini: width < 300
    readonly property bool short: height < 150
    readonly property bool showHeader: hasMedia && !short
    readonly property bool showProgress: hasMedia && trackLength > 0 && !short

    readonly property int pad: Math.round(Math.max(16, Math.min(28, width * 0.061)))
    readonly property real gap: Math.max(3, Math.round(width * 0.011))
    readonly property int count: Math.max(10, Math.min(Cava.barCount, Math.round((width - 2 * pad) / 17)))
    readonly property real barWidth: Math.max(4, ((width - 2 * pad) - gap * (count - 1)) / count)

    readonly property real axis: short ? height * 0.5 : roomy ? height * 0.517 : height * 0.58
    readonly property real baseHalf: short ? Math.max(4, Math.min(8, height * 0.06)) : roomy ? 10 : mini ? 6 : 8
    readonly property real reach: height * (short ? 0.30 : roomy ? 0.25 : mini ? 0.19 : 0.22)

    readonly property real progressWidth: roomy ? 154 : Math.max(90, Math.round(width * 0.28))
    readonly property real progressY: short ? height - 12 : roomy ? height - 42 : mini ? height - 22 : height - 32

    property real elapsed: 0
    property real mprisPosition: -1
    property real idlePhase: 0.6
    property var smoothed: []
    property bool smoothReady: false

    function syncPosition(force) {
        const p = Number(player?.position ?? 0);
        if (!isFinite(p))
            return;
        if (force || mprisPosition < 0 || Math.abs(p - mprisPosition) > 0.05) {
            mprisPosition = p;
            elapsed = Math.max(0, p);
        }
    }

    function targetHalf(index) {
        if (playing) {
            const level = Math.pow(Math.max(0, Math.min(1, levels[index] ?? 0)), 0.8);
            return baseHalf + level * reach;
        }
        const wave = 0.5 + 0.5 * Math.sin(idlePhase + index * (Math.PI * 2 / Math.max(1, count)));
        return Math.max(barWidth * 0.62, baseHalf * 0.55 + wave * baseHalf * 1.1);
    }

    function seedSmooth() {
        const out = [];
        for (let i = 0; i < count; i++)
            out.push(targetHalf(i));
        smoothed = out;
        smoothReady = true;
    }

    function advance(dt) {
        if (!smoothReady || smoothed.length !== count)
            seedSmooth();
        // Idle ripple advances at the same angular speed as the old 120 ms tick (0.42 rad per 0.12 s).
        if (!playing)
            idlePhase += dt * 3.5;
        // Frame-rate-independent easing: snappy attack, instant falloff for active bars,
        // slower settle into the idle wave.
        const attack = 1 - Math.exp(-dt / 0.015);
        const idle = 1 - Math.exp(-dt / 0.20);
        const out = [];
        for (let i = 0; i < count; i++) {
            const cur = smoothed[i] ?? targetHalf(i);
            const target = targetHalf(i);
            const alpha = playing ? (target > cur ? attack : 1) : idle;
            out.push(cur + (target - cur) * alpha);
        }
        smoothed = out;
    }

    Component.onCompleted: {
        if (live) syncPosition(true);
        seedSmooth();
    }
    onLiveChanged: {
        if (live) syncPosition(true);
        if (live && Theme.reduceMotion) seedSmooth();
    }
    onPlayerChanged: if (live) syncPosition(true)
    onWidthChanged: if (!smoothReady || Theme.reduceMotion) seedSmooth()
    onHeightChanged: if (!smoothReady || Theme.reduceMotion) seedSmooth()
    onCountChanged: seedSmooth()
    onPlayingChanged: if (Theme.reduceMotion || !smoothReady) seedSmooth()
    onLevelsChanged: if (root.live && Theme.reduceMotion) seedSmooth()

    Connections {
        target: root.player
        function onPositionChanged() { if (root.live) root.syncPosition(false); }
        function onIsPlayingChanged() { if (root.live) root.syncPosition(true); }
        function onTrackTitleChanged() { if (root.live) root.syncPosition(true); }
        function onTrackArtistChanged() { if (root.live) root.syncPosition(true); }
        function onLengthChanged() { if (root.live) root.syncPosition(true); }
    }

    // Smooth progress between MPRIS position updates; runs only while media is playing and the widget is live.
    Timer {
        interval: 500
        repeat: true
        running: root.live && root.mediaPlaying && root.trackLength > 0
        onTriggered: {
            if (!root.player)
                return;
            const p = Number(root.player.position ?? 0);
            if (isFinite(p) && Math.abs(p - root.mprisPosition) > 0.05) {
                root.mprisPosition = p;
                root.elapsed = Math.max(0, Math.min(p, root.trackLength));
                return;
            }
            if (root.trackLength > 0) {
                let next = root.elapsed + 0.5;
                if (next >= root.trackLength)
                    next -= root.trackLength;
                root.elapsed = next;
            }
        }
    }

    Connections {
        target: Theme
        function onReduceMotionChanged() { if (Theme.reduceMotion) root.seedSmooth(); }
    }

    // Per-frame interpolation (vsync, ~60 Hz) for both the active bars and the idle ripple.
    // Runs only while the desktop overlay is live and reduceMotion is off.
    FrameAnimation {
        id: frameAnim
        running: root.live && !Theme.reduceMotion
        onTriggered: {
            const ms = frameAnim.smoothFrameTime > 0 ? frameAnim.smoothFrameTime : frameAnim.frameTime;
            const dt = Math.max(0.001, Math.min(0.05, ms / 1000));
            root.advance(dt);
        }
    }

    // Top: track header.
    Label {
        visible: root.showHeader && !root.mini
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.roomy ? 24 : 8
        text: root.stateText
        color: root.mediaPlaying ? Theme.accent : Theme.overlay
        font.pixelSize: root.roomy ? Math.max(8, Theme.fontSize - 3) : Math.max(7, Theme.fontSize - 4)
        font.weight: Font.DemiBold
        font.letterSpacing: root.roomy ? 2.0 : 1.6
    }

    Label {
        visible: root.showHeader
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.roomy ? 40 : root.mini ? 10 : 20
        width: Math.min(root.width - 44, root.width - (root.roomy ? 140 : root.mini ? 44 : 80))
        horizontalAlignment: Text.AlignHCenter
        text: root.titleText
        color: Theme.text
        font.pixelSize: root.roomy ? Math.round(Theme.fontSize * 1.4)
            : root.mini ? Math.max(11, Theme.fontSize + 1) : Math.max(13, Theme.fontSize + 3)
        font.weight: Font.DemiBold
        elide: Text.ElideRight
    }

    Label {
        visible: root.showHeader && root.artistText.length > 0
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.roomy ? 64 : root.mini ? 29 : 41
        width: Math.min(root.width - 44, root.width - (root.roomy ? 160 : root.mini ? 44 : 100))
        horizontalAlignment: Text.AlignHCenter
        text: root.artistText
        color: Theme.subtext
        opacity: 0.92
        font.pixelSize: root.roomy ? Theme.fontSize : Math.max(9, Theme.fontSize - 1)
        elide: Text.ElideRight
    }

    // Middle: mirrored center-axis spectrum.
    Item {
        id: bars
        anchors.fill: parent
        opacity: root.playing ? 1 : 0.62
        Behavior on opacity { NumberAnimation { duration: Theme.ms(220) } }

        Rectangle {
            x: root.pad - 8
            y: root.axis
            width: root.width - 2 * (root.pad - 8)
            height: 1
            color: Theme.text
            opacity: 0.14
        }

        Rectangle {
            x: root.width / 2 - 2
            y: root.axis - 1
            width: 4
            height: 4
            radius: 2
            color: Theme.text
            opacity: 0.22
        }

        Repeater {
            model: root.count

            Rectangle {
                id: bar
                required property int index
                readonly property real half: root.smoothed[index] ?? root.baseHalf
                readonly property color tint: Theme.mix(Theme.accent, Theme.special, root.count > 1 ? index / (root.count - 1) : 0)

                x: root.pad + index * (root.barWidth + root.gap)
                y: root.axis - height / 2
                width: root.barWidth
                height: Math.max(root.barWidth, half * 2)
                radius: width / 2
                color: tint
                opacity: 0.95

                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.30) }
                        GradientStop { position: 0.22; color: Qt.rgba(1, 1, 1, 0.0) }
                        GradientStop { position: 0.78; color: Qt.rgba(1, 1, 1, 0.0) }
                        GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.20) }
                    }
                }
            }
        }
    }

    // Bottom: playback progress.
    Item {
        visible: root.showProgress
        x: (root.width - root.progressWidth) / 2
        y: root.progressY - 1.5
        width: root.progressWidth
        height: 3

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Qt.alpha(Theme.text, 0.13)
        }

        Rectangle {
            width: parent.width * root.progress
            height: parent.height
            radius: height / 2
            color: Theme.accent
        }

        Rectangle {
            x: parent.width * root.progress - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: root.roomy ? 7.2 : 6
            height: width
            radius: width / 2
            color: "#dcf6ff"
        }
    }

    Label {
        visible: root.showProgress && !root.mini
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.height - (root.roomy ? 17 : 9) - implicitHeight
        text: TimeDate.clock(root.elapsed) + " / " + TimeDate.clock(root.trackLength)
        color: Theme.overlay
        font.pixelSize: root.roomy ? Math.max(8, Theme.fontSize - 2) : Math.max(8, Theme.fontSize - 4)
        font.weight: Font.Medium
    }

    Label {
        visible: !root.hasMedia && !root.short
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.progressY - implicitHeight / 2
        text: "Play some music"
        color: Theme.overlay
        font.pixelSize: root.roomy ? Math.max(9, Theme.fontSize - 1) : Math.max(8, Theme.fontSize - 2)
    }

    MouseArea {
        anchors.fill: parent
        visible: root.hasMedia
        cursorShape: Qt.PointingHandCursor
        onClicked: root.player?.togglePlaying()
    }
}
