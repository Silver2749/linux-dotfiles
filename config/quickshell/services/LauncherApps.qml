pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/quickshell"
    readonly property string usageFile: stateDir + "/launcher.json"
    readonly property string recentFile: stateDir + "/launcher-recent.json"
    property var usage: ({})
    property var usageLast: ({})

    readonly property var apps: DesktopEntries.applications.values
        .filter(e => !e.noDisplay)
        .sort((a, b) => a.name.localeCompare(b.name))

    // Entries kept out of the trie's tree, as in dhr-launcher.
    readonly property var trieHiddenIds: ["xfce4-about", "avahi-discover", "bssh", "bvnc", "qv4l2", "qvidcap", "lstopo", "uuctl", "codium", "xgps", "xgpsspeed"]

    // Runs the apps whose entries ask for a terminal.
    readonly property string terminalName: (Quickshell.env("TERMINAL") || "kitty").replace(/^.*\//, "")

    // The trie launcher's view of the same entries: the fields dhr-launcher's
    // AppRegistry gives its apps, plus the resolved icon source and the
    // scoring fields used when a query walks off the tree.
    readonly property var trieApps: {
        const list = [];
        for (const e of apps) {
            if (trieHiddenIds.includes(e.id) || !e.name || !(e.command && e.command.length > 0))
                continue;
            const command = Array.from(e.command ?? []);
            const keywords = Array.from(e.keywords ?? []);
            const words = e.name.toLowerCase().split(/[\s\-_.,:;()\[\]\/+·]+/).filter(w => w.length > 0);
            const actions = Array.from(e.actions ?? []).filter(a => a.command && a.command.length > 0).map(a => ({
                name: a.name,
                icon: a.icon || "",
                command: Array.from(a.command ?? []),
                action: a
            }));
            list.push({
                id: e.id,
                name: e.name,
                genericName: e.genericName || "",
                comment: e.comment || "",
                keywords: keywords,
                categories: Array.from(e.categories ?? []),
                icon: iconFor(e),
                iconName: e.icon || "",
                exec: e.execString || "",
                command: command,
                workingDirectory: e.workingDirectory || "",
                terminal: !!e.runInTerminal,
                actions: actions,
                entry: e,
                _name: e.name.toLowerCase(),
                _words: words,
                _initials: words.map(w => w[0]).join(""),
                _generic: (e.genericName || "").toLowerCase(),
                _keywords: keywords.map(k => k.toLowerCase()),
                _exec: (e.id + " " + command.map(w => w.replace(/^.*\//, "")).join(" ")).toLowerCase(),
                _comment: (e.comment || "").toLowerCase()
            });
        }
        list.sort((a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: "base" }));
        return list;
    }

    function search(q, category) {
        const pool = category ? apps.filter(e => e.categories.includes(category)) : apps;
        if (q === "")
            return Settings.launcher.mostUsedFirst
                ? pool.slice().sort((a, b) => (usage[b.id] ?? 0) - (usage[a.id] ?? 0) || a.name.localeCompare(b.name))
                : pool;
        const scored = [];
        for (const e of pool) {
            const s = score(e, q);
            if (s >= 0)
                scored.push({ e: e, s: s });
        }
        return scored
            .sort((a, b) => a.s - b.s || (usage[b.e.id] ?? 0) - (usage[a.e.id] ?? 0) || a.e.name.localeCompare(b.e.name))
            .map(x => x.e);
    }

    function score(e, q) {
        const name = e.name.toLowerCase();
        if (name.startsWith(q))
            return 0;
        if (name.split(/[\s\-_.]+/).some(w => w.startsWith(q)))
            return 1;
        if (name.includes(q))
            return 2;
        const extra = [e.genericName, e.comment].concat(e.keywords, e.categories).join(" ").toLowerCase();
        return extra.includes(q) ? 3 : -1;
    }

    // How much an app's use weighs in the trie (0 for never, up to ~185):
    // log-scaled launches and a small lift for having been used today.
    function usageWeight(app) {
        if (!app)
            return 0;
        const u = usage[app.id];
        if (!u)
            return 0;
        const recent = Date.now() - (usageLast[app.id] ?? 0) < 86400000 ? 25 : 0;
        return Math.min(160, 40 * Math.log2(1 + u)) + recent;
    }

    // Search for the trie's grafted rows when a query leaves the tree.
    // Mirrors dhr-launcher's AppRegistry.search: every term has to match;
    // name matches first, then what the app is, its keywords, command,
    // description and letters in order, with a lift for use.
    function searchTrie(query) {
        const terms = String(query ?? "").trim().toLowerCase().split(/\s+/).filter(t => t.length > 0);
        if (terms.length === 0)
            return trieApps;
        const scored = [];
        for (const app of trieApps) {
            let total = 0;
            for (const t of terms) {
                const s = trieScore(app, t);
                if (s <= 0) {
                    total = 0;
                    break;
                }
                total += s;
            }
            if (total > 0)
                scored.push({ app: app, score: total + usageWeight(app) });
        }
        scored.sort((a, b) => b.score - a.score || a.app.name.localeCompare(b.app.name));
        return scored.map(s => s.app);
    }

    function trieScore(app, t) {
        const name = app._name;
        if (name === t)
            return 1000;
        if (name.startsWith(t))
            return 900 - name.length;
        const word = app._words.findIndex(w => w.startsWith(t));
        if (word > 0)
            return 700 - word * 10;
        if (t.length > 1 && app._initials.startsWith(t))
            return 650;
        const at = name.indexOf(t);
        if (at > 0)
            return 500 - at;
        if (app._generic.includes(t))
            return 400;
        if (app._keywords.some(k => k.startsWith(t)))
            return 380;
        if (app._exec.includes(t))
            return 300;
        if (t.length > 2 && app._comment.includes(t))
            return 200;
        return trieSubsequence(name, t);
    }

    // Letters in order, the closer together the better ("fm" in "EZ File
    // Manager"); 0 when they're spread too thin to mean it.
    function trieSubsequence(text, t) {
        if (t.length < 2)
            return 0;
        let at = -1;
        let first = -1;
        for (const c of t) {
            at = text.indexOf(c, at + 1);
            if (at < 0)
                return 0;
            if (first < 0)
                first = at;
        }
        const spread = at - first + 1 - t.length;
        return spread > t.length * 3 ? 0 : 120 - spread * 4 - first;
    }

    function iconFor(e) {
        if (e.icon.startsWith("/"))
            return "file://" + e.icon;
        return Quickshell.iconPath(Quickshell.hasThemeIcon(e.icon) ? e.icon : "application-x-executable");
    }

    function recordLaunch(e) {
        if (!e || !e.id)
            return;
        const counts = Object.assign({}, usage);
        counts[e.id] = (counts[e.id] ?? 0) + 1;
        usage = counts;
        usageView.setText(JSON.stringify(counts));
        const last = Object.assign({}, usageLast);
        last[e.id] = Date.now();
        usageLast = last;
        recentView.setText(JSON.stringify(last));
    }

    function launch(e) {
        recordLaunch(e);
        if (e.runInTerminal)
            Apps.terminal(e.command);
        else
            e.execute();
    }

    // Launch a normalized trie app, or one of its desktop actions.
    function launchTrie(app, action) {
        if (!app)
            return;
        if (action) {
            if (app.terminal)
                Apps.terminal(action.command);
            else
                action.action.execute();
            recordLaunch(app.entry);
            return;
        }
        launch(app.entry);
    }

    function forget() {
        usage = {};
        usageLast = {};
        usageView.setText("{}");
        recentView.setText("{}");
    }

    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", stateDir])

    FileView {
        id: usageView
        path: root.usageFile
        printErrors: false
        onLoaded: {
            try {
                root.usage = JSON.parse(text());
            } catch (err) {
                root.usage = {};
            }
        }
    }

    FileView {
        id: recentView
        path: root.recentFile
        printErrors: false
        onLoaded: {
            try {
                root.usageLast = JSON.parse(text());
            } catch (err) {
                root.usageLast = {};
            }
        }
    }
}
