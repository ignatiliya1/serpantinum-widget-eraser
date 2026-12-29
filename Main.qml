// Holes in desktop widgets. The shell has no plugin hook for changing its own widgets, so this uses two things it has:
//  - WidgetRegistry's table of editor controls takes any component: that's the erase button, and the button is handed
//    the editor.
//  - the same table names the file of every widget face. Pointing it at Probe.qml and straight back, before anything is
//    drawn, tells which window the widgets are in.
// No shell file is changed. If a later version works differently, widgets are simply shown whole.
import QtQuick
import Quickshell
import qs
import qs.sdk
import qs.widgets
import "Bridge.js" as Bridge

PluginMain {
    id: root
    property var cuts: ({})           // screen name -> ScreenCut
    property var hosts: ({})          // screen name -> the item all its widgets are in
    property var masks: []
    property var autoScreens: []      // screens with a widget on auto
    property Item editor: null
    property Item overlay: null
    property bool touching: false     // the table is being changed by us
    property int tries: 0
    property bool gone: false

    readonly property string mark: "ignatiliya.widget-eraser"
    readonly property url probeUrl: Qt.resolvedUrl("Probe.qml")

    Component { id: buttonComp; EraseButton { main: root } }
    Component { id: maskComp; EraseMask {} }
    Component { id: overlayComp; EraserOverlay {} }
    Component {
        id: watchComp
        Connections {
            property string screenName: ""
            function onChildrenChanged() { Qt.callLater(root.scan); }
        }
    }
    Instantiator {
        model: Quickshell.screens
        delegate: ScreenCut { required property var modelData; screenInfo: modelData; main: root }
    }

    // ---- the erase button: one more control for every kind of widget
    function setTypes(map) { touching = true; WidgetRegistry.pluginTypes = map; touching = false; }
    // fresh = the shell made its own entries anew (another language): start from those, ours hold the old names
    function addButtons(fresh) {
        if (gone) return;
        let map = Object.assign({}, WidgetRegistry.pluginTypes), types = WidgetRegistry.types, changed = false;
        for (let key in types) {
            let type = fresh === true && WidgetRegistry.builtinTypes[key] || types[key];
            let list = type.additionalSettings || [];
            if (list.some(x => x.mark === mark)) continue;
            map[key] = Object.assign({}, type, { additionalSettings: list.concat([{ mark: mark, row: "top", component: buttonComp }]) });
            changed = true;
        }
        if (changed) setTypes(map);
    }
    function renewButtons() { addButtons(true); }
    function removeButtons() {
        let map = {}, all = WidgetRegistry.pluginTypes;
        for (let key in all) {
            if (!WidgetRegistry.isPluginType(key)) continue;
            map[key] = Object.assign({}, all[key], { additionalSettings: (all[key].additionalSettings || []).filter(x => x.mark !== mark) });
        }
        setTypes(map);
    }
    Connections {
        target: WidgetRegistry
        function onPluginTypesChanged() { if (!root.touching) Qt.callLater(root.addButtons); }
        function onBuiltinTypesChanged() { Qt.callLater(root.renewButtons); }
    }

    // ---- the desktop's widgets
    function addScreen(cut) { cuts = Object.assign({}, cuts, { [cut.name]: cut }); look(); }
    function dropScreen(cut) {
        if (cuts[cut.name] !== cut) return;
        let c = Object.assign({}, cuts), h = Object.assign({}, hosts);
        delete c[cut.name];
        delete h[cut.name];
        cuts = c;
        hosts = h;
    }
    function missing() { return Object.keys(cuts).filter(n => cuts[n].hasWidgets && !hosts[n]); }
    function look() { tries = 0; lookTimer.restart(); }
    Timer {
        id: lookTimer
        interval: 100 + 400 * root.tries
        onTriggered: {
            if (root.missing().length === 0) return;
            root.probe();
            if (root.missing().length > 0 && ++root.tries < 6) restart();
        }
    }
    function probe() {
        let before = WidgetRegistry.pluginTypes, types = WidgetRegistry.types, fake = {}, found = {};
        for (let key in types) {
            let variants = {};
            for (let v in types[key].variants) variants[v] = Object.assign({}, types[key].variants[v], { file: String(probeUrl) });
            fake[key] = Object.assign({}, types[key], { variants: variants });
        }
        Bridge.report = item => {
            let loader = item.parent, widget = loader ? loader.parent : null;
            if (widget && widget.parent && widget.customProps !== undefined && widget.screen) found[widget.screen.name] = widget.parent;
        };
        try { setTypes(fake); } finally { setTypes(before); Bridge.report = null; }
        for (let name in found) if (hosts[name] !== found[name]) watchComp.createObject(root, { target: found[name] });
        hosts = Object.assign({}, hosts, found);
        scan();
    }

    // ---- masks
    function scan() {
        if (gone) return;
        for (let name in hosts) {
            let host = hosts[name];
            for (let w of host ? Array.from(host.children) : []) {
                if (w.customProps === undefined || w.wId === undefined) continue;
                addMask(w, Array.from(w.children).find(c => c.faceUrl !== undefined), name);
            }
        }
        if (!editor) return;
        for (let p of Array.from(editor.workspaceArea.children))
            if (p.wProps !== undefined && p.preview) addMask(p, p.preview, editor.redactorWindow.targetScreen.name);
    }
    function maskOf(owner) { return masks.find(m => m.owner === owner) || null; }
    function addMask(owner, face, screenName) {
        if (!face || maskOf(owner)) return;
        let m = maskComp.createObject(owner, { main: root, owner: owner, face: face, screenName: screenName });
        if (m) masks = masks.concat([m]);
        recount();
    }
    function dropMask(m) { if (gone) return; masks = masks.filter(x => x !== m); recount(); }
    function recount() { Qt.callLater(countAuto); }
    function countAuto() {
        if (gone) return;
        let names = masks.filter(m => m && m.auto).map(m => m.screenName).filter((n, i, a) => a.indexOf(n) === i).sort();
        if (names.join("|") !== autoScreens.join("|")) autoScreens = names;
    }

    // ---- the editor
    function seeEditor(ed) {
        if (editor === ed) return;
        editor = ed;
        watchComp.createObject(root, { target: ed.workspaceArea });
        scan();
    }
    Connections {
        target: WidgetSync
        // the editor is only known through a button, and those show up with a selection: select a widget for no longer
        // than this function runs, so the previews have their holes from the start
        function onRedactModeChanged(monitor, active) {
            if (!active || root.editor) return;
            let name = Object.keys(root.hosts).find(n => WidgetSync.matchesMonitor(n, monitor));
            let w = name && root.hosts[name] ? Array.from(root.hosts[name].children).find(c => c.customProps !== undefined && !c.faceMissing) : null;
            if (!w) return;
            WidgetSync.openRedactor(monitor, String(w.wId));
            if (!root.editor) return;
            root.editor.selectedId = "";
            root.editor.host.targetSelectedWidgetId = "";
        }
    }
    function startErasing(button) {
        if (overlay || !editor || !editor.selectedProxy) return;
        let controls = button;
        while (controls.parent && controls.parent !== editor) controls = controls.parent;
        overlay = overlayComp.createObject(editor, { main: root, editor: editor, controls: controls });
    }

    onLoaded: addButtons()
    // unloading comes while everything still works; on destruction the masks could not put the widgets back any more
    onUnloading: leave()
    Component.onDestruction: leave()
    function leave() {
        if (gone) return;
        gone = true;
        if (overlay) overlay.done();
        for (let m of masks) if (m) { m.off = true; m.destroy(); }
        removeButtons();
    }
}
