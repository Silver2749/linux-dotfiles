pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import QtQuick

// The colour scheme each wallpaper would give the desktop, for the fan
// wallpaper picker: the ribbon, blade fills, hub and picker accents wear
// these colours.
//
// Adapted from Umbriel (dhrruvsharma/shell, GPL-3.0). scripts/wallpaper-
// palettes.py runs matugen as a dry run with the same options theme.sh
// uses (settings.json's theme mode and scheme, or monochrome when glass is
// neutral), so a card shows the palette its wallpaper will actually set.
// Results are cached in ~/.cache/quickshell/pikadots-wallpaper-palettes.json
// by file name and mtime.
Singleton {
    id: root

    readonly property string dir: Wallpaper.folder
    // theme.sh's effective inputs: THEME_MODE and THEME_SCHEME.
    readonly property string themeMode: Settings.appearance.themeMode || "auto"
    readonly property string themeScheme: Glass.neutral ? "monochrome" : (Settings.appearance.scheme || "auto")
    readonly property string schemeKey: themeMode + "|" + themeScheme

    // File name -> { m: mtime (s), s: bytes, w, h, c: { role: "#rrggbb" } };
    // `e` instead of `c` when matugen couldn't read the image.
    property var entries: ({})
    // Bumped whenever `entries` changes.
    property int revision: 0
    readonly property bool scanning: worker.running
    property int total: 0
    property int read: 0

    signal scanFinished

    property bool _loaded: false
    property var _files: []
    property bool _again: false
    property var _batch: ({})
    // Failed reads get one more try per shell start (the failure may have
    // been transient rather than a bad image).
    property var _retried: ({})

    function entry(name) {
        return entries[name] ?? null;
    }

    // The scheme for a file name, or null until it's read.
    function scheme(name) {
        const e = entries[name];
        return e && e.c ? e.c : null;
    }

    // matugen's seed when an image has no colour to give (Google blue).
    readonly property string fallbackSeed: "#4285f4"

    // The colour a wallpaper stands for (its scheme's source colour; grey
    // for a colourless one), or "" until it's read.
    function swatch(name) {
        const s = scheme(name);
        if (!s)
            return "";
        return s.source_color === fallbackSeed ? s.surface_container_highest : s.source_color;
    }

    // Where a wallpaper goes in the colour sort: round the hue wheel from
    // red, greys from dark to light, unread last.
    function hueKey(name) {
        const s = scheme(name);
        if (!s)
            return 3;
        const c = Qt.color(s.source_color);
        if (s.source_color === fallbackSeed || c.hslSaturation < 0.12 || c.hslHue < 0)
            return 1 + Qt.color(s.surface_container_highest).hslLightness;
        return (c.hslHue + 0.035) % 1;
    }

    // A scheme's dress (the picker's try-on colours).
    function dressOf(s) {
        return {
            surface: s.surface_container,
            raised: s.surface_container_high,
            low: s.surface_container_low,
            ink: s.on_surface,
            muted: s.on_surface_variant,
            line: s.outline_variant,
            accent: s.primary,
            accentInk: s.on_primary
        };
    }

    // Reads whatever isn't cached yet. `files`: [{ fileName, modified }],
    // the ones wanted first first.
    function ensure(files) {
        _files = files;
        _ensure();
    }

    function _ensure() {
        if (!_loaded)
            return;
        if (worker.running) {
            _again = true;
            return;
        }
        const keep = {};
        for (const f of _files)
            keep[f.fileName] = true;
        const kept = {};
        let pruned = false;
        for (const k in entries) {
            if (keep[k])
                kept[k] = entries[k];
            else
                pruned = true;
        }
        if (pruned) {
            entries = kept;
            revision++;
            saveTimer.restart();
        }
        const missing = [];
        for (const f of _files) {
            const e = entries[f.fileName];
            const m = f.modified ? Math.floor(f.modified.getTime() / 1000) : -1;
            if (!e || (m >= 0 && e.m !== m))
                missing.push(f.fileName);
            else if (e.e && !_retried[f.fileName]) {
                _retried[f.fileName] = true;
                missing.push(f.fileName);
            }
        }
        if (missing.length === 0)
            return;
        total = missing.length;
        read = 0;
        worker.command = ["env", "THEME_MODE=" + themeMode, "THEME_SCHEME=" + themeScheme,
            "nice", "-n", "19", "python3", Quickshell.shellPath("scripts/wallpaper-palettes.py"), dir].concat(missing);
        worker.running = true;
    }

    // New palette settings: read every card again.
    onSchemeKeyChanged: {
        if (!_loaded)
            return;
        _batch = ({});
        _retried = ({});
        worker.running = false;
        entries = ({});
        revision++;
        saveTimer.restart();
        _ensure();
    }

    // Moves names still waiting to the front of the queue.
    function prioritize(names) {
        if (worker.running && names.length > 0)
            worker.write(names.join("\t") + "\n");
    }

    function _flush() {
        const keys = Object.keys(_batch);
        if (keys.length === 0)
            return;
        const next = Object.assign({}, entries);
        for (const k of keys)
            next[k] = _batch[k];
        _batch = {};
        entries = next;
        revision++;
        saveTimer.restart();
    }

    Process {
        id: worker
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                try {
                    const r = JSON.parse(line);
                    const name = r.n;
                    delete r.n;
                    root._batch[name] = r;
                    root.read++;
                    flushTimer.start();
                } catch (e) {
                    console.warn("wallpaper swatches:", e);
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim())
                    console.warn("wallpaper swatches:", text.trim());
            }
        }
        onExited: {
            root._flush();
            root.scanFinished();
            if (root._again) {
                root._again = false;
                Qt.callLater(root._ensure);
            }
        }
    }

    Timer {
        id: flushTimer
        interval: 250
        onTriggered: root._flush()
    }

    Timer {
        id: saveTimer
        interval: 1500
        onTriggered: cache.setText(JSON.stringify({ version: 1, scheme: root.schemeKey, entries: root.entries }))
    }

    FileView {
        id: cache
        path: Quickshell.env("HOME") + "/.cache/quickshell/pikadots-wallpaper-palettes.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (d && d.version === 1 && d.entries && d.scheme === root.schemeKey)
                    root.entries = d.entries;
            } catch (e) {
                console.warn("wallpaper swatches: unreadable cache,", e);
            }
            root.revision++;
            root._loaded = true;
            root._ensure();
        }
        onLoadFailed: {
            root._loaded = true;
            root._ensure();
        }
    }
}
