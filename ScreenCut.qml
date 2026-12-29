// One screen: its saved widgets, and the wallpaper's subject as a mask once a widget there is on auto
import QtQuick
import Quickshell.Io
import qs

Item {
    id: cut
    required property var main
    required property var screenInfo
    readonly property var plugin: main.plugin
    readonly property string name: screenInfo.name
    width: screenInfo.width
    height: screenInfo.height

    readonly property string wall: (Wallpaper.screenWallpaperPaths || {})[name] || ""
    readonly property bool video: /\.(mp4|webm|mkv|mov|avi|gif|m4v)$/i.test(wall)
    // auto = drawn characters, else people and objects, else depth. depth:N = everything nearer than N (0..100)
    readonly property string kind: (plugin.setting("kinds", {}) || {})[wall] || "auto"
    readonly property bool wanted: main.autoScreens.indexOf(name) >= 0
    readonly property string file: wall ? plugin.cacheDir + "/" + Qt.md5([wall, width, height, kind].join("|")) + ".png" : ""

    property string readyFile: ""
    property int rev: 0
    property var info: ({})
    property string error: ""
    property bool busy: false
    property bool again: false
    readonly property string url: wanted && !video && readyFile !== "" && readyFile === file ? "file://" + encodeURI(readyFile) + "?" + rev : ""

    onWantedChanged: Qt.callLater(need)
    onFileChanged: Qt.callLater(need)
    onVideoChanged: Qt.callLater(need)

    function setKind(k) {
        let all = Object.assign({}, plugin.setting("kinds", {}) || {});
        if (k === "auto") delete all[wall]; else all[wall] = k;
        plugin.setSetting("kinds", all);
    }

    function need() {
        if (!wanted) return;
        if (wall === "" || video) { error = video ? "video" : "wall"; return; }
        if (busy) { again = true; return; }
        let target = file;
        busy = true;
        error = "";
        let started = plugin.exec(["sh", "-c",
            'p="$1/env/bin/python"; [ -x "$p" ] || exit 3; shift; exec "$p" -I "$@"',
            "sh", plugin.dataDir, plugin.path + "/cutout.py", wall, target, kind, String(width), String(height)], (code, out, err) => {
            busy = false;
            if (code === 0) {
                try { info = JSON.parse(out); } catch (e) { info = {}; }
                readyFile = target;
                rev++;
            } else {
                error = code === 4 ? "none" : code === 3 ? "setup" : "failed";
                if (error === "failed") plugin.log.error("cutout: " + err.trim().split("\n").pop());
            }
            if (again) { again = false; need(); }
        });
        if (!started) { busy = false; error = "failed"; }
    }

    readonly property bool hasWidgets: {
        let _loaded = layout.loaded;
        try { return JSON.parse(layout.text()).length > 0; } catch (e) { return false; }
    }
    onHasWidgetsChanged: main.look()
    FileView {
        id: layout
        path: Caching.stateDir + "/widgets/" + cut.name.replace(/[^a-zA-Z0-9_-]/g, "_") + "/layout.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
    Component.onCompleted: main.addScreen(cut)
    Component.onDestruction: if (main) main.dropScreen(cut)
}
