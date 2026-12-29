// The holes of one widget: a mask that is opaque where the widget stays. It switches the widget's own layer on while
// there is something to hide, and puts it back when it goes.
// Strokes are shares of the widget's size, so they follow resizing: [{e: 1 erase / 0 bring back, r, p: [x, y, ...]}]
import QtQuick

Canvas {
    id: mask
    required property var main
    required property Item owner      // the widget, or its preview in the editor
    required property Item face       // what gets the holes
    required property string screenName
    property var live: null           // the stroke being painted

    readonly property var props: (owner ? (owner.wProps !== undefined ? owner.wProps : owner.customProps) : null) || ({})
    readonly property bool auto: props.eraseAuto === true
    readonly property var list: {
        if (!mask.props.eraseStrokes) return [];
        try { let l = JSON.parse(mask.props.eraseStrokes); return Array.isArray(l) ? l : []; } catch (e) { return []; }
    }
    readonly property var cut: auto ? (main.cuts[screenName] || null) : null
    readonly property string cutUrl: cut ? cut.url : ""
    property string cutHeld: ""
    property bool off: false          // a Binding only puts the old value back while it lives: switch off, then destroy
    readonly property bool active: !off && (list.length > 0 || live !== null || cutUrl !== "")

    // where the widget is on the screen, for the wallpaper's mask
    readonly property real cx: owner ? owner.x + owner.width / 2 : 0
    readonly property real cy: owner ? owner.y + owner.height / 2 : 0
    readonly property real turn: owner ? owner.wRotation || 0 : 0

    width: face ? face.width : 0
    height: face ? face.height : 0
    visible: false
    layer.enabled: true

    Binding { target: mask.face; property: "layer.enabled"; value: true; when: mask.active }
    Binding { target: mask.face; property: "layer.smooth"; value: true; when: mask.active }
    Binding { target: mask.face; property: "layer.effect"; value: effect; when: mask.active }
    Component { id: effect; EraseEffect { maskSource: mask } }

    function takeCut() {
        if (!available) return;
        if (cutHeld !== "" && cutHeld !== cutUrl) unloadImage(cutHeld);
        cutHeld = cutUrl;
        if (cutUrl !== "") loadImage(cutUrl);
        requestPaint();
    }
    onAutoChanged: main.recount()
    onCutUrlChanged: takeCut()
    onAvailableChanged: takeCut()
    onImageLoaded: requestPaint()
    onListChanged: requestPaint()
    onLiveChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onCxChanged: if (cutUrl !== "") requestPaint()
    onCyChanged: if (cutUrl !== "") requestPaint()
    onTurnChanged: if (cutUrl !== "") requestPaint()
    Component.onDestruction: if (main) main.dropMask(mask)

    onPaint: {
        let g = getContext("2d");
        g.reset();
        g.fillStyle = g.strokeStyle = "#ffffff";
        g.fillRect(0, 0, width, height);
        if (cutUrl !== "" && isImageLoaded(cutUrl)) {
            g.save();
            g.globalCompositeOperation = "destination-out";
            g.translate(width / 2, height / 2);
            g.rotate(-turn * Math.PI / 180);
            g.drawImage(cutUrl, -cx, -cy, cut.width, cut.height);
            g.restore();
        }
        g.lineCap = g.lineJoin = "round";
        let unit = Math.sqrt(width * height);
        for (let s of live ? list.concat([live]) : list) {
            let r = s.r * unit, p = s.p;
            g.globalCompositeOperation = s.e ? "destination-out" : "source-over";
            g.beginPath();
            g.arc(p[0] * width, p[1] * height, r, 0, 2 * Math.PI);
            g.fill();
            if (p.length < 4) continue;
            g.lineWidth = 2 * r;
            g.beginPath();
            g.moveTo(p[0] * width, p[1] * height);
            for (let i = 2; i < p.length; i += 2) g.lineTo(p[i] * width, p[i + 1] * height);
            g.stroke();
        }
    }
}
