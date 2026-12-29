import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import QtQuick
import qs.services
import qs.widgets
import qs.wallpaper

// Wallpaper picker (Super+Shift+W, `qs ipc call wallpaper toggle`): the fan
// from Umbriel (dhrruvsharma/shell, GPL-3.0). Blades of whole wallpapers
// open from a numbered dial on the screen's edge; each blade is a slit onto
// its wallpaper at full-screen size, the one in front widest and the rest
// narrowing towards the dial's sides. Browsing turns the fan. The picker
// wears the front wallpaper's palette (WallpaperSwatches), read with
// matugen as a dry run, on its accents, ribbon and blade fills.
//
// Keys: arrows/wheel browse, Home/End/PgUp/PgDn, R random, Enter set, F
// favourite, S sort, Space peek, Tab local/favourites, Esc close. Mouse:
// drag up/down to turn the fan, drag the dial along the screen's edge
// (double-click sends it back to the right edge), click a blade to bring it
// in front, double-click any to set it, click the front blade to peek.
OverlayWindow {
    id: picker

    layerNamespace: "quickshell-wallpaper"
    backdropOpacity: 0
    hideWhenFaded: false
    closeOnBackdrop: false

    // ── What's in the fan ────────────────────────────────────────────────
    property string mode: "local"
    readonly property var modes: ["local", "favorites"]
    readonly property bool favoritesOnly: mode === "favorites"
    readonly property var sorts: ["name", "colour", "newest"]
    readonly property string sort: sorts.includes(Settings.wallpaper.sort) ? Settings.wallpaper.sort : "name"
    readonly property var favorites: Settings.wallpaper.favorites ?? []

    property var allWallpapers: []
    property var sortedWallpapers: []
    readonly property var displayedWallpapers: favoritesOnly ? sortedWallpapers.filter(w => favorites.indexOf(w.fileName) >= 0) : sortedWallpapers
    readonly property int count: displayedWallpapers.length
    property int currentIndex: -1
    readonly property var currentEntry: currentIndex >= 0 && currentIndex < count ? displayedWallpapers[currentIndex] : null
    readonly property string currentName: currentEntry ? currentEntry.fileName : ""
    property string frontName: ""
    property bool modeChanging: false

    readonly property string choiceStyle: ["grow", "transition", "stay"].includes(Settings.wallpaper.choice) ? Settings.wallpaper.choice : "grow"
    // "transition": the wallpaper to set once the picker has gone.
    property string pendingSet: ""
    property bool dying: false

    // ── The fan ──────────────────────────────────────────────────────────
    readonly property real u: Math.max(0.6, Math.min(width / 1920, height / 1200))
    property real pos: 0
    readonly property int side: 9
    readonly property int slots: 2 * side + 3

    // The hub rides a track round the screen, 66 px in from the sides and
    // the foot, below the head at the top; its place is kept as fractions
    // of the screen.
    readonly property real hubInset: 66 * u
    readonly property real hubTop: 210 * u
    readonly property real hubR: 59 * u
    property bool hubDragging: false
    property real hubDragX: 0
    property real hubDragY: 0
    readonly property point hubAt: hubDragging ? hubTrack(hubDragX, hubDragY)
        : hubTrack((Settings.wallpaper.hubX ?? 1) * width, (Settings.wallpaper.hubY ?? 0.5) * height)
    property real hubX: hubAt.x
    property real hubY: hubAt.y
    // The way the fan faces, at the middle of the screen (radians from
    // leftward, positive down, as the blades' rays: 0 on the right edge).
    readonly property real fanAim: Math.atan2(height / 2 - hubY, hubX - width / 2)
    readonly property real fanMax: 88 * Math.PI / 180
    readonly property real fanFocus: Math.min(0.6 * fanMax, Math.atan(0.55 * Math.min(width, height) / Math.max(1, rayLength(fanAim))))
    readonly property real fanRatio: 0.68
    // Dragging this far turns the fan by a blade.
    readonly property real fanPitch: 110 * u
    // Open while the picker is (folded into a line through the hub while
    // it's dealt, or for a peek).
    readonly property real fold: deal * (1 - peek)
    // The blade in front opening over the whole screen as it's chosen.
    property real fanOpen: 0
    // The caption and the buttons sit at the foot on the left, or on the
    // right with the hub low on the left half, and keep clear of a hub low
    // on their side.
    readonly property bool footRight: hubY > height * 0.55 && hubX < width / 2
    readonly property real footRoom: Math.max(160 * u, Math.min(width * 0.5,
        hubY > height * 0.55 ? (footRight ? width - hubX : hubX) - hubR - 72 * u : width))

    Behavior on hubX {
        enabled: picker.hubDragging
        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
    }
    Behavior on hubY {
        enabled: picker.hubDragging
        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
    }

    // The point of the hub's track nearest (x, y).
    function hubTrack(x, y) {
        const l = hubInset, r = Math.max(l, width - hubInset);
        const t = Math.min(hubTop, height / 2), b = Math.max(t, height - hubInset);
        x = Math.max(l, Math.min(r, x));
        y = Math.max(t, Math.min(b, y));
        const dl = x - l, dr = r - x, dt = y - t, db = b - y;
        const m = Math.min(dl, dr, dt, db);
        if (m === dr)
            return Qt.point(r, y);
        if (m === dl)
            return Qt.point(l, y);
        if (m === db)
            return Qt.point(x, b);
        return Qt.point(x, t);
    }

    // How far a ray from the hub goes before it leaves the screen.
    function rayLength(a) {
        const dx = -Math.cos(a), dy = Math.sin(a);
        let t = 1e9;
        if (dx < -1e-6)
            t = Math.min(t, hubX / -dx);
        else if (dx > 1e-6)
            t = Math.min(t, (width - hubX) / dx);
        if (dy < -1e-6)
            t = Math.min(t, hubY / -dy);
        else if (dy > 1e-6)
            t = Math.min(t, (height - hubY) / dy);
        return t;
    }

    // Keeps the hub where it was let go.
    function placeHub() {
        if (!hubDragging)
            return;
        const p = hubTrack(hubDragX, hubDragY);
        Settings.wallpaper.hubX = p.x / Math.max(1, width);
        Settings.wallpaper.hubY = p.y / Math.max(1, height);
        hubDragging = false;
    }

    // The ray `t` blades from the middle of the one in front (its edges
    // are at ±0.5), in radians from the way the fan faces (fanAim),
    // negative anticlockwise.
    function fanAngle(t) {
        const a = Math.abs(t);
        const F = fanFocus, M = fanMax;
        let r = a <= 0.5 ? 2 * F * a : F + (M - F) * (1 - Math.pow(fanRatio, a - 0.5)) / (1 - Math.pow(fanRatio, side));
        r = Math.min(r, M);
        if (fanOpen > 0) {
            // The one in front widens to the whole half-turn, the rest
            // squeezed into what's left of it.
            const Fo = F + (M - F) * fanOpen;
            r = a <= 0.5 ? r * Fo / F : Fo + (r - F) * (M - Fo) / (M - F);
        }
        return (t < 0 ? -1 : 1) * r * fold;
    }

    // ── Choreography, 0..1 ───────────────────────────────────────────────
    property real shown: 0
    // The blades being dealt (they rise from below, the middle first).
    property real deal: 0
    readonly property bool closing: closeAnim.running
    // Peeking: the fan steps aside for a clear view of the wallpaper.
    property bool peekHeld: false
    property bool peekKept: false
    property real peekPressedAt: 0
    property real peek: peekHeld || peekKept ? 1 : 0

    Behavior on peek {
        NumberAnimation { duration: Theme.ms(300); easing.type: Easing.OutCubic }
    }

    // ── Choosing, in the fan ─────────────────────────────────────────────
    property var chosen: null
    readonly property bool choosing: chosen !== null
    property bool chosenSet: false
    property real hush: 0

    // ── Helpers ──────────────────────────────────────────────────────────
    function isActive(entry) {
        return !!entry && Wallpaper.path === entry.filePath;
    }

    // A card's name.
    function titleOf(entry) {
        if (!entry)
            return "";
        return entry.fileName.replace(/\.[^.]+$/, "").replace(/[-_]+/g, " ").trim() || entry.fileName;
    }

    function bytes(n) {
        return n >= 1048576 ? (n / 1048576).toFixed(1) + " MB" : Math.max(1, Math.round(n / 1024)) + " KB";
    }

    // The line under a card's name.
    function metaOf(entry) {
        if (!entry)
            return "";
        const parts = [];
        const dot = entry.fileName.lastIndexOf(".");
        if (dot > 0)
            parts.push(entry.fileName.substring(dot + 1).toUpperCase());
        const e = WallpaperSwatches.entry(entry.fileName);
        if (e && e.w > 0)
            parts.push(e.w + " × " + e.h);
        if (entry.size > 0)
            parts.push(bytes(entry.size));
        return parts.join("  ·  ");
    }

    function schemeOf(entry) {
        return entry ? WallpaperSwatches.scheme(entry.fileName) : null;
    }

    function pictureOf(entry) {
        return entry ? entry.fileUrl : "";
    }

    function swatchOf(entry) {
        return entry ? WallpaperSwatches.swatch(entry.fileName) : "";
    }

    function isFavourite(name) {
        return !!name && favorites.indexOf(name) >= 0;
    }

    function toggleFavorite(name) {
        if (!name)
            return;
        const next = favorites.slice();
        const i = next.indexOf(name);
        if (i >= 0)
            next.splice(i, 1);
        else
            next.push(name);
        Settings.wallpaper.favorites = next;
    }

    function backdropShows(entry) {
        if (!entry || !backdrop.ready)
            return false;
        const src = String(backdrop.front.source);
        return src !== "" && src === pictureOf(entry);
    }

    // ── The list ─────────────────────────────────────────────────────────
    function rebuildList() {
        const arr = [];
        for (let i = 0; i < folderModel.count; i++) {
            arr.push({
                fileName: folderModel.get(i, "fileName"),
                filePath: folderModel.get(i, "filePath"),
                fileUrl: String(folderModel.get(i, "fileUrl")),
                modified: folderModel.get(i, "fileModified"),
                size: folderModel.get(i, "fileSize")
            });
        }
        allWallpapers = arr;
        resort();
        // Colours for the cards near the wallpaper on screen first.
        const at = Math.max(0, arr.findIndex(w => w.filePath === Wallpaper.path));
        WallpaperSwatches.ensure(arr.map((w, i) => ({ w, d: Math.abs(i - at) })).sort((a, b) => a.d - b.d).map(x => x.w));
    }

    function resort() {
        const list = allWallpapers.map((w, i) => ({ w, i }));
        if (sort === "newest") {
            list.sort((a, b) => (b.w.modified - a.w.modified) || (a.i - b.i));
        } else if (sort === "colour") {
            const key = {};
            for (const x of list)
                key[x.w.fileName] = WallpaperSwatches.hueKey(x.w.fileName);
            list.sort((a, b) => (key[a.w.fileName] - key[b.w.fileName]) || (a.i - b.i));
        }
        sortedWallpapers = list.map(x => x.w);
    }

    function setSort(s) {
        if (s === sort || choosing)
            return;
        reshuffle(() => {
            Settings.wallpaper.sort = s;
            resort();
        });
    }

    function setMode(m) {
        if (m === mode || choosing)
            return;
        reshuffle(() => {
            modeChanging = true;
            mode = m;
            Qt.callLater(refocus);
        });
    }

    // After the list changes: a new source (or a first list) starts on the
    // wallpaper on screen, or its first card; otherwise the card in front
    // stays in front wherever it went.
    function refocus() {
        const list = displayedWallpapers;
        let i = -1;
        if (modeChanging || frontName === "") {
            modeChanging = false;
            i = list.findIndex(w => w.filePath === Wallpaper.path);
        } else {
            i = list.findIndex(w => w.fileName === frontName);
            if (i < 0)
                i = Math.min(currentIndex, list.length - 1);
        }
        if (i < 0)
            i = list.length > 0 ? 0 : -1;
        if (i !== currentIndex || Math.abs(pos - Math.max(0, i)) > 0.001)
            place(i);
        frontName = i >= 0 ? list[i].fileName : "";
    }

    // Straight to a blade, no travel.
    function place(i) {
        posAnim.stop();
        currentIndex = i;
        pos = Math.max(0, i);
    }

    // To a blade, the fan turning; a long way is cut short.
    function go(i) {
        if (count === 0 || choosing)
            return;
        i = Math.max(0, Math.min(count - 1, i));
        currentIndex = i;
        posAnim.stop();
        if (Math.abs(i - pos) > side + 2)
            pos = i - Math.sign(i - pos) * 3;
        posAnim.to = i;
        posAnim.start();
    }

    function step(d) {
        go(currentIndex < 0 ? 0 : currentIndex + d);
    }

    function random() {
        if (count > 1)
            go((currentIndex + 1 + Math.floor(Math.random() * (count - 1))) % count);
    }

    // A new source or order: the fan is put away, `change` made out of
    // sight, and the new fan dealt.
    function reshuffle(change) {
        if (shuffleAnim.running && shuffleAnim.change) {
            const pending = shuffleAnim.change;
            shuffleAnim.change = null;
            pending();
        }
        if (!visible || closing || openAnim.running || choosing) {
            change();
            return;
        }
        shuffleAnim.change = change;
        shuffleAnim.restart();
    }

    // ── Acting on the blade in front ─────────────────────────────────────
    function isSet(entry) {
        return isActive(entry);
    }

    function pickCurrent() {
        const e = currentEntry;
        if (!e || isActive(e) || choosing || closing)
            return;
        if (choiceStyle === "transition") {
            pendingSet = e.filePath;
            closePicker();
            return;
        }
        if (choiceStyle === "stay") {
            Wallpaper.apply(e.filePath);
            return;
        }
        choose(e);
    }

    // "transition": the picker goes first and the wallpaper is set once
    // it's gone, so the theme change plays in plain view.
    function flushPending() {
        if (pendingSet === "")
            return;
        const p = pendingSet;
        pendingSet = "";
        Wallpaper.apply(p);
    }

    // The blade goes to the middle of the screen, opens and gives way to
    // the full-screen preview; then the wallpaper is set and the picker
    // closes over it.
    function choose(e) {
        posAnim.stop();
        if (shuffleAnim.running) {
            const change = shuffleAnim.change;
            shuffleAnim.change = null;
            shuffleAnim.stop();
            if (change)
                change();
        }
        openAnim.stop();
        backdropTimer.stop();
        peekKept = false;
        peekHeld = false;
        const picture = pictureOf(e);
        if (picture)
            backdrop.show(picture);
        chosenSet = false;
        chosen = e;
        fanRiseAnim.restart();
    }

    // In the middle: set the wallpaper, or open at once if it's already
    // the wallpaper on screen.
    function arrived() {
        if (!chosen)
            return;
        if (isActive(chosen)) {
            startBloom();
            return;
        }
        applyTimeout.restart();
        Wallpaper.apply(chosen.filePath);
    }

    function startBloom() {
        if (!chosen || !choosing || fanBloomAnim.running)
            return;
        applyTimeout.stop();
        fanBloomAnim.restart();
    }

    function bloomed() {
        closePicker();
    }

    // Back into the fan (Esc before it opens over the screen).
    function returnCard() {
        if (!choosing || fanBackAnim.running || fanBloomAnim.running)
            return;
        applyTimeout.stop();
        fanRiseAnim.stop();
        chosenSet = false;
        place(currentIndex);
        fanBackAnim.restart();
    }

    function resetChoice() {
        fanRiseAnim.stop();
        fanBloomAnim.stop();
        fanBackAnim.stop();
        applyTimeout.stop();
        fanOpen = 0;
        chosen = null;
        chosenSet = false;
        hush = 0;
    }

    function togglePeek() {
        if (!choosing)
            peekKept = !peekKept;
    }

    function handleWheel(d) {
        if (choosing)
            return;
        if (Math.sign(d) !== Math.sign(wheelAcc))
            wheelAcc = 0;
        wheelAcc += d;
        while (wheelAcc >= 120) {
            step(-1);
            wheelAcc -= 120;
        }
        while (wheelAcc <= -120) {
            step(1);
            wheelAcc += 120;
        }
        wheelReset.restart();
    }

    property real wheelAcc: 0
    Timer {
        id: wheelReset
        interval: 400
        onTriggered: picker.wheelAcc = 0
    }

    // ── Opening and closing ──────────────────────────────────────────────
    function closePicker() {
        if (closeAnim.running)
            return;
        if (picker.open)
            picker.open = false;
        closeAnim.restart();
    }

    onOpening: {
        closeAnim.stop();
        flushPending();
        resetChoice();
        peekKept = false;
        peekHeld = false;
        frontName = "";
        mode = "local";
        modeChanging = true;
        const i = displayedWallpapers.findIndex(w => w.filePath === Wallpaper.path);
        place(i >= 0 ? i : (count > 0 ? 0 : -1));
        backdrop.show(currentEntry ? pictureOf(currentEntry) : "");
        openAnim.restart();
        Qt.callLater(() => {
            refocus();
            keys.forceActiveFocus();
        });
    }

    onOpenChanged: {
        if (!open && visible && !closeAnim.running)
            closeAnim.restart();
    }

    Component.onCompleted: place(-1)

    Component.onDestruction: {
        dying = true;
        flushPending();
    }

    onCurrentIndexChanged: {
        const e = displayedWallpapers[currentIndex];
        frontName = e ? e.fileName : "";
    }

    onDisplayedWallpapersChanged: {
        if (!dying)
            Qt.callLater(refocus);
    }

    onCurrentEntryChanged: {
        if (choosing)
            return;
        backdropTimer.restart();
        // Colours for the blades in hand first.
        if (WallpaperSwatches.scanning) {
            const names = [];
            for (let d = 0; d <= side; d++) {
                for (const i of d === 0 ? [currentIndex] : [currentIndex - d, currentIndex + d]) {
                    const e = displayedWallpapers[i];
                    if (e && !WallpaperSwatches.entry(e.fileName))
                        names.push(e.fileName);
                }
            }
            WallpaperSwatches.prioritize(names);
        }
    }

    Connections {
        target: Wallpaper

        // The wallpaper was set: let the chosen blade open over the screen.
        function onPathChanged() {
            if (picker.choosing && picker.chosen && picker.isActive(picker.chosen) && !fanRiseAnim.running && !fanBloomAnim.running)
                picker.startBloom();
        }
    }

    Connections {
        target: WallpaperSwatches

        // The colour sort, once every colour is in.
        function onScanFinished() {
            if (picker.sort === "colour")
                picker.reshuffle(picker.resort);
        }
    }

    IpcHandler {
        target: "wallpaper"

        function toggle(): void {
            picker.toggle();
        }
    }

    // ── Animations ───────────────────────────────────────────────────────
    NumberAnimation {
        id: posAnim
        target: picker
        property: "pos"
        duration: Theme.ms(380)
        easing.type: Easing.OutCubic
    }

    SequentialAnimation {
        id: shuffleAnim

        property var change: null

        NumberAnimation { target: picker; property: "deal"; to: 0.1; duration: Theme.ms(170); easing.type: Easing.InQuad }
        ScriptAction {
            script: {
                const c = shuffleAnim.change;
                shuffleAnim.change = null;
                if (c)
                    c();
            }
        }
        NumberAnimation { target: picker; property: "deal"; to: 1; duration: Theme.ms(560); easing.type: Easing.OutCubic }
    }

    ParallelAnimation {
        id: openAnim
        NumberAnimation { target: picker; property: "shown"; to: 1; duration: Theme.ms(380); easing.type: Easing.OutCubic }
        NumberAnimation { target: picker; property: "deal"; to: 1; duration: Theme.ms(760); easing.type: Easing.OutCubic }
    }

    ParallelAnimation {
        id: closeAnim
        NumberAnimation { target: picker; property: "shown"; to: 0; duration: Theme.ms(picker.choosing ? 340 : 240); easing.type: Easing.InCubic }
        NumberAnimation { target: picker; property: "deal"; to: 0; duration: Theme.ms(220); easing.type: Easing.InCubic }
        onFinished: {
            picker.visible = false;
            picker.flushPending();
            picker.resetChoice();
        }
    }

    // 1. The blade in front opens a little and the picker steps back;
    // 2. it opens over the whole screen, the rest squeezed out to the hub.
    ParallelAnimation {
        id: fanRiseAnim
        NumberAnimation { target: picker; property: "shown"; to: 1; duration: Theme.ms(300); easing.type: Easing.OutCubic }
        NumberAnimation { target: picker; property: "deal"; to: 1; duration: Theme.ms(420); easing.type: Easing.OutCubic }
        NumberAnimation { target: picker; property: "hush"; to: 1; duration: Theme.ms(420); easing.type: Easing.OutCubic }
        NumberAnimation { target: picker; property: "fanOpen"; to: 0.16; duration: Theme.ms(620); easing.type: Easing.OutCubic }
        onFinished: picker.arrived()
    }

    SequentialAnimation {
        id: fanBloomAnim
        ScriptAction { script: picker.chosenSet = true }
        NumberAnimation { target: picker; property: "fanOpen"; to: 1; duration: Theme.ms(950); easing.type: Easing.InOutCubic }
        ScriptAction { script: picker.bloomed() }
    }

    // Back into the fan.
    ParallelAnimation {
        id: fanBackAnim
        NumberAnimation { target: picker; property: "fanOpen"; to: 0; duration: Theme.ms(520); easing.type: Easing.OutCubic }
        NumberAnimation { target: picker; property: "hush"; to: 0; duration: Theme.ms(420); easing.type: Easing.OutCubic }
        onFinished: {
            picker.chosen = null;
            picker.chosenSet = false;
        }
    }

    // If the wallpaper config never updates, don't leave the picker stuck.
    Timer {
        id: applyTimeout
        interval: 2500
        onTriggered: picker.startBloom()
    }

    Timer {
        id: backdropTimer
        interval: 110
        onTriggered: {
            if (picker.choosing)
                return;
            if (!picker.visible && !picker.open)
                return;
            const e = picker.currentEntry;
            backdrop.show(e ? picker.pictureOf(e) : "");
        }
    }

    // ── Wallpaper folder ─────────────────────────────────────────────────
    FolderListModel {
        id: folderModel
        folder: "file://" + Wallpaper.folder
        nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp"]
        caseSensitive: false
        showDirs: false
        sortField: FolderListModel.Name
        onCountChanged: picker.rebuildList()
    }

    // ── The try-on: the picker wears the front blade's colours ───────────
    Item {
        id: tint

        readonly property var dress: {
            WallpaperSwatches.revision;
            const s = picker.schemeOf(picker.currentEntry);
            return s ? WallpaperSwatches.dressOf(s) : null;
        }

        property color accent: dress ? dress.accent : Theme.accent
        property color accentInk: dress ? dress.accentInk : Theme.accentText
        property color surface: dress ? dress.low : Theme.base
        property color raised: dress ? dress.raised : Theme.surface
        property color ink: dress ? dress.ink : Theme.text
        property color muted: dress ? dress.muted : Theme.subtext
        property color line: dress ? dress.line : Theme.overlay

        visible: false

        Behavior on accent { ColorAnimation { duration: Theme.ms(420); easing.type: Easing.OutCubic } }
        Behavior on accentInk { ColorAnimation { duration: Theme.ms(420); easing.type: Easing.OutCubic } }
        Behavior on surface { ColorAnimation { duration: Theme.ms(420); easing.type: Easing.OutCubic } }
        Behavior on raised { ColorAnimation { duration: Theme.ms(420); easing.type: Easing.OutCubic } }
        Behavior on ink { ColorAnimation { duration: Theme.ms(420); easing.type: Easing.OutCubic } }
        Behavior on muted { ColorAnimation { duration: Theme.ms(420); easing.type: Easing.OutCubic } }
        Behavior on line { ColorAnimation { duration: Theme.ms(420); easing.type: Easing.OutCubic } }
    }

    // ── The picture ──────────────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0.55 * picker.shown * (1 - picker.hush)
    }

    WallpaperBackdrop {
        id: backdrop
        anchors.fill: parent
        opacity: picker.shown
    }

    // The wheel browses wherever it turns; a click on the picture peeks.
    MouseArea {
        anchors.fill: parent
        enabled: !picker.choosing
        onClicked: picker.togglePeek()
        onWheel: wheel => {
            picker.handleWheel(wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : -wheel.angleDelta.x);
            wheel.accepted = true;
        }
    }

    // ── Keys ─────────────────────────────────────────────────────────────
    Item {
        id: keys
        anchors.fill: parent
        focus: true

        Keys.onPressed: event => {
            const k = event.key;
            // While a blade is chosen: Esc sends it back, or closes if it's
            // already opening over the screen.
            if (picker.choosing) {
                if (k === Qt.Key_Escape && !event.isAutoRepeat) {
                    if (!fanBloomAnim.running && !fanBackAnim.running)
                        picker.returnCard();
                }
                event.accepted = true;
                return;
            }
            if (k === Qt.Key_Escape) {
                if (picker.peekKept)
                    picker.peekKept = false;
                else
                    picker.closePicker();
            } else if (k === Qt.Key_Left || k === Qt.Key_Up) {
                picker.step(-1);
            } else if (k === Qt.Key_Right || k === Qt.Key_Down) {
                picker.step(1);
            } else if (k === Qt.Key_Home) {
                picker.go(0);
            } else if (k === Qt.Key_End) {
                picker.go(picker.count - 1);
            } else if (k === Qt.Key_PageUp) {
                picker.step(-picker.side);
            } else if (k === Qt.Key_PageDown) {
                picker.step(picker.side);
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                picker.pickCurrent();
            } else if (k === Qt.Key_Space) {
                if (!event.isAutoRepeat) {
                    picker.peekHeld = true;
                    picker.peekPressedAt = Date.now();
                }
            } else if (k === Qt.Key_F) {
                picker.toggleFavorite(picker.currentName);
            } else if (k === Qt.Key_S) {
                picker.setSort(picker.sorts[(picker.sorts.indexOf(picker.sort) + 1) % picker.sorts.length]);
            } else if (k === Qt.Key_R) {
                picker.random();
            } else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
                picker.setMode(picker.modes[(picker.modes.indexOf(picker.mode) + (k === Qt.Key_Tab ? 1 : picker.modes.length - 1)) % picker.modes.length]);
            } else {
                return;
            }
            event.accepted = true;
        }

        Keys.onReleased: event => {
            if (event.key !== Qt.Key_Space || event.isAutoRepeat || picker.choosing)
                return;
            picker.peekHeld = false;
            // A tap keeps the peek (or ends a kept one).
            if (Date.now() - picker.peekPressedAt < 240)
                picker.peekKept = !picker.peekKept;
            event.accepted = true;
        }
    }

    // ── The fan ──────────────────────────────────────────────────────────
    Item {
        id: fanLayer

        anchors.fill: parent
        visible: picker.shown > 0

        // Drag up or down to turn the fan.
        DragHandler {
            id: fanDrag

            property real from: 0

            target: null
            xAxis.enabled: false
            enabled: !picker.choosing
            onActiveChanged: {
                if (active) {
                    posAnim.stop();
                    from = picker.pos;
                } else {
                    // A flick carries on a little.
                    picker.go(Math.round(picker.pos - centroid.velocity.y / picker.fanPitch * 0.2));
                }
            }
            onActiveTranslationChanged: {
                if (!active || picker.count === 0)
                    return;
                picker.pos = Math.max(-0.45, Math.min(picker.count - 0.55, from - activeTranslation.y / picker.fanPitch));
                picker.currentIndex = Math.max(0, Math.min(picker.count - 1, Math.round(picker.pos)));
            }
        }

        // Click a blade to bring it in front, the one in front to peek (a
        // double-click on any sets it).
        MouseArea {
            id: fanMouse

            property int hoveredIdx: -1
            property int clickedIdx: -1

            // The blade under a point: by its angle round the hub, from
            // the way the fan faces.
            function bladeAt(x, y) {
                let psi = Math.atan2(y - picker.hubY, picker.hubX - x) - picker.fanAim;
                psi = Math.atan2(Math.sin(psi), Math.cos(psi));
                for (let i = 0; i < blades.count; i++) {
                    const b = blades.itemAt(i);
                    if (b && b.visible && psi >= b.a0 - picker.fanAim && psi < b.a1 - picker.fanAim)
                        return b.idx;
                }
                return -1;
            }

            anchors.fill: parent
            hoverEnabled: true
            enabled: !picker.choosing
            cursorShape: hoveredIdx >= 0 && hoveredIdx !== picker.currentIndex ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPositionChanged: mouse => hoveredIdx = bladeAt(mouse.x, mouse.y)
            onExited: hoveredIdx = -1
            onClicked: mouse => {
                const i = bladeAt(mouse.x, mouse.y);
                if (i >= 0 && i !== picker.currentIndex) {
                    picker.go(i);
                } else {
                    clickedIdx = i;
                    peekDelay.restart();
                }
            }
            onDoubleClicked: mouse => {
                peekDelay.stop();
                const i = bladeAt(mouse.x, mouse.y);
                if (i >= 0) {
                    picker.go(i);
                    picker.pickCurrent();
                }
            }
            onWheel: wheel => {
                picker.handleWheel(wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : -wheel.angleDelta.x);
                wheel.accepted = true;
            }

            Timer {
                id: peekDelay
                interval: 260
                onTriggered: picker.togglePeek()
            }
        }

        // The blades, stacked among themselves (the shade, the hub and the
        // caption stay over them).
        Item {
            anchors.fill: parent

            Repeater {
                id: blades
                model: picker.slots

                FanWedge {
                    id: blade

                    required property int index
                    // The card nearest the fan's position of those this slot
                    // can hold (every `slots`-th), so as the fan turns each
                    // slot takes a new card out of sight.
                    readonly property int idx: index + picker.slots * Math.round((picker.pos - index) / picker.slots)
                    readonly property real d: idx - picker.pos
                    readonly property real ad: Math.abs(d)
                    readonly property bool live: idx >= 0 && idx < picker.count && ad < picker.side + 1
                    readonly property var entry: live ? picker.displayedWallpapers[idx] : null
                    // 1 for the blade in front.
                    readonly property real near: Math.max(0, 1 - ad)
                    readonly property bool chosenOne: picker.choosing && !!entry && !!picker.chosen && entry.fileName === picker.chosen.fileName
                    readonly property bool hovered: fanMouse.hoveredIdx === idx && !picker.choosing && near < 0.5
                    // In front and still (or chosen): the preview under it is
                    // the same picture; the blade gives way to it.
                    readonly property bool backed: !!entry && (chosenOne || (near > 0.98 && !picker.choosing)) && picker.backdropShows(entry)
                    readonly property string swatch: {
                        WallpaperSwatches.revision;
                        return entry ? picker.swatchOf(entry) : "";
                    }
                    property real give: backed ? 1 : 0
                    property real lit: hovered ? 1 : 0

                    Behavior on give {
                        NumberAnimation { duration: Theme.ms(260); easing.type: Easing.OutCubic }
                    }
                    Behavior on lit {
                        NumberAnimation { duration: Theme.ms(160); easing.type: Easing.OutCubic }
                    }

                    screenW: picker.width
                    screenH: picker.height
                    hubX: picker.hubX
                    hubY: picker.hubY
                    a0: picker.fanAim + picker.fanAngle(d - 0.5)
                    a1: picker.fanAim + picker.fanAngle(d + 0.5)
                    visible: live && a1 - a0 > 0.0004 && opacity > 0.01
                    // (A chosen one's neighbours are squeezed out to the hub
                    // rather than faded.)
                    opacity: Math.min(1, picker.fold * 3) * (chosenOne ? 1 : 1 - Math.pow(picker.fanOpen, 4))
                    source: pic
                    sourceAspect: pic.implicitWidth > 0 && pic.implicitHeight > 0 ? pic.implicitWidth / pic.implicitHeight : 16 / 9
                    picture: pic.status === Image.Ready ? 1 : 0
                    solid: 1 - give
                    fill: swatch !== "" ? Qt.darker(swatch, 2.2) : "#14161a"
                    dim: Math.min(0.5, 0.16 + 0.05 * ad) * (1 - near) * (1 - 0.7 * lit)
                    shade: 0.4 * (1 - near)
                    edge0: (0.45 + 0.55 * Math.max(near, lit)) * (1 - picker.fanOpen)
                    edge1: Math.max(near, lit) * (1 - picker.fanOpen)
                    lineColor: Qt.rgba(tint.accent.r, tint.accent.g, tint.accent.b, 0.4)
                    lineWidth: 1.3 * picker.u

                    Image {
                        id: pic
                        visible: false
                        source: blade.entry ? picker.pictureOf(blade.entry) : ""
                        // Cut to the screen's shape, at a little over half its
                        // size: the blade in front at rest is the full-size
                        // preview under it.
                        sourceSize: Qt.size(Math.ceil(picker.width * 0.6), Math.ceil(picker.height * 0.6))
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                    }
                }
            }
        }

        // Shade at the head and the foot, over the blades, so the header
        // and the caption read on any picture; it lifts while peeking.
        Rectangle {
            anchors.fill: parent
            opacity: picker.shown * (1 - 0.85 * picker.peek) * (1 - picker.hush)
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.62) }
                GradientStop { position: 0.12; color: Qt.rgba(0, 0, 0, 0.3) }
                GradientStop { position: 0.24; color: Qt.rgba(0, 0, 0, 0.05) }
                GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0) }
                GradientStop { position: 0.8; color: Qt.rgba(0, 0, 0, 0.16) }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.58) }
            }
        }

        FanHub {
            id: hub

            x: picker.hubX - width / 2
            y: picker.hubY - height / 2
            visible: opacity > 0.01
            opacity: Math.min(1, picker.deal * 1.5) * (1 - picker.peek) * (1 - picker.fanOpen)
            scale: (0.55 + 0.45 * Math.min(1, picker.deal * 1.3)) * (picker.hubDragging ? 1.08 : hubGrip.containsMouse ? 1.03 : 1)
            u: picker.u
            aim: picker.fanAim
            held: picker.hubDragging
            number: picker.count > 0 ? picker.currentIndex + 1 : 0
            total: String(picker.count)
            label: picker.favoritesOnly ? "Favourites" : "All wallpapers"
            spin: -picker.pos * 12
            accent: tint.accent
            ink: tint.ink
            muted: tint.muted
            surface: tint.surface

            Behavior on scale {
                enabled: picker.deal >= 1
                NumberAnimation { duration: Theme.ms(160); easing.type: Easing.OutCubic }
            }

            // Drag the dial along the screen's edge; a double-click sends
            // it back to the right edge's middle.
            MouseArea {
                id: hubGrip

                // Where on the dial it was taken, from its middle.
                property real grabX: 0
                property real grabY: 0

                anchors.centerIn: parent
                width: hub.size
                height: width
                hoverEnabled: true
                preventStealing: true
                enabled: !picker.choosing
                cursorShape: picker.hubDragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPressed: mouse => {
                    const p = mapToItem(fanLayer, mouse.x, mouse.y);
                    grabX = p.x - picker.hubX;
                    grabY = p.y - picker.hubY;
                    picker.hubDragX = picker.hubX;
                    picker.hubDragY = picker.hubY;
                    picker.hubDragging = true;
                }
                onPositionChanged: mouse => {
                    if (!pressed)
                        return;
                    const p = mapToItem(fanLayer, mouse.x, mouse.y);
                    picker.hubDragX = p.x - grabX;
                    picker.hubDragY = p.y - grabY;
                }
                onReleased: picker.placeHub()
                onCanceled: picker.placeHub()
                onDoubleClicked: {
                    picker.hubDragging = false;
                    Settings.wallpaper.hubX = 1;
                    Settings.wallpaper.hubY = 0.5;
                }
            }
        }

        // The blade in front: its name, and what it is.
        Column {
            id: caption

            x: picker.footRight ? picker.width - width - 48 * picker.u : 48 * picker.u
            y: actions.y - height - 16 * picker.u
            width: Math.min(implicitWidth, picker.footRoom)
            spacing: 4 * picker.u
            visible: picker.count > 0 && opacity > 0.01
            opacity: Math.max(0, picker.deal * 1.6 - 0.6) * (1 - picker.peek) * (1 - picker.hush)

            Label {
                x: picker.footRight ? parent.width - width : 0
                width: Math.min(implicitWidth, picker.footRoom)
                text: picker.titleOf(picker.currentEntry)
                elide: Text.ElideRight
                font.pixelSize: 26 * picker.u
                font.weight: Font.Bold
                color: "white"
            }

            Label {
                x: picker.footRight ? parent.width - width : 0
                width: Math.min(implicitWidth, picker.footRoom)
                text: {
                    WallpaperSwatches.revision;
                    return picker.metaOf(picker.currentEntry);
                }
                elide: Text.ElideRight
                font.pixelSize: 12 * picker.u
                color: Qt.alpha("white", 0.72)
            }
        }
    }

    // ── Above the blade in front: what Enter does ────────────────────────
    Row {
        id: actions

        readonly property var entry: picker.currentEntry
        readonly property bool active: picker.isActive(entry)
        readonly property bool fav: !!entry && picker.isFavourite(entry.fileName)

        x: picker.footRight ? parent.width - width - 48 * picker.u : 48 * picker.u
        y: parent.height - height - 44 * picker.u + (1 - picker.deal) * 40 * picker.u + picker.peek * 30 * picker.u
        spacing: 8 * picker.u
        visible: picker.count > 0 && !!entry && opacity > 0.05
        opacity: Math.max(0, picker.deal * 1.6 - 0.6) * (1 - picker.peek) * (1 - picker.hush)

        ClickableRect {
            id: favButton
            width: 40 * picker.u
            height: 40 * picker.u
            radius: Theme.round(20 * picker.u, width, height)
            color: favButton.hovered ? Qt.alpha(tint.surface, 0.95) : Qt.alpha(tint.surface, 0.78)
            border.width: 1
            border.color: Qt.alpha(tint.ink, 0.14)
            cursorShape: Qt.PointingHandCursor
            onClicked: picker.toggleFavorite(picker.currentName)

            Icon {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 1
                name: "favorite"
                filled: actions.fav
                size: Math.round(20 * picker.u)
                color: actions.fav ? "#ff5c7a" : tint.ink
            }
        }

        ClickableRect {
            id: setButton

            readonly property bool idle: !actions.active

            width: setRow.implicitWidth + 32 * picker.u
            height: 40 * picker.u
            radius: Theme.round(20 * picker.u, width, height)
            clip: true
            color: actions.active ? Qt.alpha(tint.surface, 0.82)
                : setButton.hovered ? Qt.lighter(tint.accent, 1.08) : tint.accent
            border.width: actions.active ? 1 : 0
            border.color: Qt.alpha(tint.ink, 0.14)
            cursorShape: idle ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: picker.pickCurrent()

            Row {
                id: setRow
                anchors.centerIn: parent
                spacing: 8 * picker.u

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: actions.active ? "check_circle" : "wallpaper"
                    filled: actions.active
                    size: Math.round(19 * picker.u)
                    color: actions.active ? tint.accent : tint.accentInk
                }

                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: actions.active ? "On your desktop" : "Set wallpaper"
                    font.pixelSize: 14 * picker.u
                    font.weight: Font.DemiBold
                    color: actions.active ? tint.ink : tint.accentInk
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: setButton.idle
                    width: enterKey.implicitWidth + 10 * picker.u
                    height: 20 * picker.u
                    radius: Theme.round(6 * picker.u, width, height)
                    color: Qt.alpha(tint.accentInk, 0.14)

                    Label {
                        id: enterKey
                        anchors.centerIn: parent
                        text: "⏎"
                        font.pixelSize: 12 * picker.u
                        font.weight: Font.Bold
                        color: tint.accentInk
                    }
                }
            }
        }
    }

    // ── The head: title, sources, sort, the ribbon ───────────────────────
    component Glass: Rectangle {
        color: Qt.alpha(tint.surface, 0.8)
        border.width: 1
        border.color: Qt.alpha(tint.ink, 0.12)
        radius: Theme.round(20 * picker.u, width, height)
    }

    // A row of choices in a glass pill.
    component Segments: Glass {
        id: segs

        property var options: []
        property string value
        signal picked(string key)

        width: segRow.implicitWidth + 8 * picker.u
        height: 40 * picker.u
        radius: Theme.round(20 * picker.u, width, height)

        Row {
            id: segRow
            anchors.centerIn: parent
            spacing: 2 * picker.u

            Repeater {
                model: segs.options

                ClickableRect {
                    id: seg

                    required property var modelData
                    readonly property bool current: segs.value === modelData.key

                    width: segLabel.implicitWidth + 28 * picker.u
                    height: 32 * picker.u
                    radius: Theme.round(16 * picker.u, width, height)
                    color: current ? tint.accent : seg.hovered ? Qt.alpha(tint.ink, 0.08) : "transparent"
                    cursorShape: Qt.PointingHandCursor
                    onClicked: segs.picked(modelData.key)

                    Row {
                        id: segLabel
                        anchors.centerIn: parent
                        spacing: 6 * picker.u

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !!seg.modelData.icon
                            name: seg.modelData.icon ?? ""
                            filled: seg.current
                            size: Math.round(17 * picker.u)
                            color: seg.current ? tint.accentInk : tint.muted
                        }

                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            text: seg.modelData.label + (seg.modelData.key === "favorites" ? "  " + picker.favorites.length : "")
                            font.pixelSize: 13 * picker.u
                            font.weight: Font.DemiBold
                            color: seg.current ? tint.accentInk : tint.ink
                        }
                    }
                }
            }
        }
    }

    component RoundButton: ClickableRect {
        id: rb

        property string icon
        // A toggle that's on: filled with the accent.
        property bool checked: false

        width: 40 * picker.u
        height: 40 * picker.u
        radius: Theme.round(20 * picker.u, width, height)
        color: rb.checked ? (rb.hovered ? Qt.lighter(tint.accent, 1.08) : tint.accent)
            : rb.hovered ? Qt.alpha(tint.surface, 0.95) : Qt.alpha(tint.surface, 0.8)
        border.width: rb.checked ? 0 : 1
        border.color: Qt.alpha(tint.ink, 0.12)
        cursorShape: Qt.PointingHandCursor

        Icon {
            anchors.centerIn: parent
            name: rb.icon
            size: Math.round(19 * picker.u)
            color: rb.checked ? tint.accentInk : tint.ink
        }
    }

    Item {
        id: head

        x: 40 * picker.u
        y: 28 * picker.u - (1 - picker.shown) * 18 * picker.u - Math.max(picker.peek, picker.hush) * 24 * picker.u
        width: parent.width - 80 * picker.u
        height: 44 * picker.u
        opacity: picker.shown * (1 - picker.peek) * (1 - picker.hush)
        visible: opacity > 0.01

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12 * picker.u

            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: "pie_chart"
                filled: true
                size: Math.round(28 * picker.u)
                color: tint.accent
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter

                Label {
                    text: "Wallpapers"
                    font.pixelSize: 21 * picker.u
                    font.weight: Font.Bold
                    color: "white"
                }

                Label {
                    text: picker.count === 0 ? "" : (picker.currentIndex + 1) + " of " + picker.count
                        + (picker.sort === "colour" ? "  ·  by colour" : picker.sort === "newest" ? "  ·  newest first" : "  ·  by name")
                    font.pixelSize: 12 * picker.u
                    color: Qt.alpha("white", 0.72)
                }
            }
        }

        Segments {
            anchors.centerIn: parent
            options: [
                { key: "local", label: "Local", icon: "photo_library" },
                { key: "favorites", label: "Favourites", icon: "favorite" }
            ]
            value: picker.mode
            onPicked: key => picker.setMode(key)
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8 * picker.u

            // Reading colours (the first time, or new wallpapers).
            Glass {
                anchors.verticalCenter: parent.verticalCenter
                visible: WallpaperSwatches.scanning
                width: readingRow.implicitWidth + 24 * picker.u
                height: 40 * picker.u

                Row {
                    id: readingRow
                    anchors.centerIn: parent
                    spacing: 8 * picker.u

                    Spinner {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 14 * picker.u
                        arcColor: tint.accent
                        running: parent.parent.visible
                    }

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Reading colours  " + WallpaperSwatches.read + " / " + WallpaperSwatches.total
                        font.pixelSize: 12 * picker.u
                        color: tint.muted
                    }
                }
            }

            Segments {
                anchors.verticalCenter: parent.verticalCenter
                options: [
                    { key: "name", label: "Name", icon: "sort_by_alpha" },
                    { key: "colour", label: "Colour", icon: "palette" },
                    { key: "newest", label: "Newest", icon: "schedule" }
                ]
                value: picker.sort
                onPicked: key => picker.setSort(key)
            }

            RoundButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "folder_open"
                onClicked: Apps.files(Wallpaper.folder)
            }

            RoundButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "visibility"
                checked: picker.peekKept
                onClicked: picker.togglePeek()
            }

            RoundButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "close"
                onClicked: picker.closePicker()
            }
        }
    }

    SpectrumRibbon {
        id: ribbon

        // Its glimpse hangs over the hints.
        z: 5
        x: head.x
        y: head.y + head.height + 18 * picker.u
        width: head.width
        opacity: head.opacity
        visible: picker.count > 0 && opacity > 0.01
        u: picker.u
        pos: picker.pos
        span: picker.side
        accent: tint.accent
        ink: "white"
        colors: {
            WallpaperSwatches.revision;
            return picker.displayedWallpapers.map(e => picker.swatchOf(e));
        }
        favourites: {
            if (picker.favoritesOnly)
                return [];
            const favs = picker.favorites;
            const out = [];
            picker.displayedWallpapers.forEach((e, i) => {
                if (favs.indexOf(e.fileName) >= 0)
                    out.push(i);
            });
            return out;
        }
        activeIndex: picker.displayedWallpapers.findIndex(e => picker.isActive(e))
        thumbs: picker.displayedWallpapers.map(e => picker.pictureOf(e))
        names: picker.displayedWallpapers.map(e => picker.titleOf(e))
        onScrub: index => {
            posAnim.stop();
            picker.pos = index;
            picker.currentIndex = Math.round(index);
        }
        onSettle: index => picker.go(index)
    }

    // Under the ribbon: the keys.
    Glass {
        anchors.horizontalCenter: parent.horizontalCenter
        y: ribbon.y + ribbon.height + 14 * picker.u
        visible: picker.count > 0 && opacity > 0.01
        opacity: head.opacity
        width: hints.implicitWidth + 28 * picker.u
        height: 28 * picker.u
        color: Qt.alpha(tint.surface, 0.6)

        Label {
            id: hints
            anchors.centerIn: parent
            text: "↑↓ or wheel browse  ·  Enter set  ·  F favourite  ·  S sort  ·  R random  ·  Space peek  ·  Tab source  ·  Esc close"
            font.pixelSize: 12 * picker.u
            color: Qt.alpha(tint.ink, 0.78)
        }
    }

    // ── Empty, peeking ───────────────────────────────────────────────────
    Column {
        anchors.centerIn: parent
        visible: picker.count === 0 && picker.shown > 0
        opacity: picker.shown
        spacing: 12 * picker.u

        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: picker.favoritesOnly ? "heart_plus" : "hide_image"
            size: Math.round(52 * picker.u)
            color: "white"
            opacity: 0.85
        }

        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            horizontalAlignment: Text.AlignHCenter
            text: picker.favoritesOnly ? "No favourites yet: press F on a wallpaper you like"
                : "No wallpapers in " + Wallpaper.folder.replace(Wallpaper.home, "~")
            font.pixelSize: 16 * picker.u
            color: "white"
        }

        ClickableRect {
            id: emptyButton
            anchors.horizontalCenter: parent.horizontalCenter
            width: emptyRow.implicitWidth + 32 * picker.u
            height: 40 * picker.u
            radius: Theme.round(20 * picker.u, width, height)
            color: emptyButton.hovered ? Qt.lighter(tint.accent, 1.08) : tint.accent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (picker.favoritesOnly)
                    picker.setMode("local");
                else
                    Apps.files(Wallpaper.folder);
            }

            Row {
                id: emptyRow
                anchors.centerIn: parent
                spacing: 8 * picker.u

                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: picker.favoritesOnly ? "photo_library" : "folder_open"
                    size: Math.round(18 * picker.u)
                    color: tint.accentInk
                }

                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: picker.favoritesOnly ? "Show all wallpapers" : "Open wallpaper folder"
                    font.pixelSize: 14 * picker.u
                    font.weight: Font.DemiBold
                    color: tint.accentInk
                }
            }
        }
    }

    // While peeking: how to get back.
    Glass {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 30 * picker.u
        visible: opacity > 0.01
        opacity: picker.peekKept ? picker.peek * (1 - picker.hush) : 0
        width: peekRow.implicitWidth + 28 * picker.u
        height: 36 * picker.u

        Row {
            id: peekRow
            anchors.centerIn: parent
            spacing: 10 * picker.u

            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: picker.titleOf(picker.currentEntry)
                font.pixelSize: 13 * picker.u
                font.weight: Font.DemiBold
                color: tint.ink
            }

            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: "↑↓ browse  ·  Space or Esc: back to the fan"
                font.pixelSize: 12 * picker.u
                color: tint.muted
            }
        }
    }

    // Nothing under a chosen blade takes the pointer.
    MouseArea {
        z: 30
        anchors.fill: parent
        visible: picker.choosing
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onWheel: wheel => wheel.accepted = true
    }
}
