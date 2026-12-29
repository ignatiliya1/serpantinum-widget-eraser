// Erase mode, over the editor. Left drag erases, right drag brings back, wheel changes the size, Esc leaves.
import QtQuick
import QtQuick.Layouts
import qs
import qs.reusables

Item {
    id: over
    required property var main
    required property Item editor
    required property Item controls     // the widget's own controls, hidden meanwhile
    readonly property var plugin: main.plugin
    readonly property Item proxy: editor.selectedProxy
    readonly property var props: proxy ? proxy.wProps || {} : {}
    readonly property var cut: main.cuts[editor.redactorWindow.targetScreen.name] || null
    property bool restore: false
    property real size: s(48)
    readonly property bool auto: props.eraseAuto === true
    readonly property string family: cut ? cut.kind.split(":")[0] : "auto"

    function s(v) { return Scaler.s(v); }
    function setSize(v) { size = Math.max(4, Math.min(600, v)); }
    function strokes() { try { return JSON.parse(props.eraseStrokes || "[]"); } catch (e) { return []; } }
    function save(list) { if (proxy) editor.setWidgetProperty("eraseStrokes", list.length ? JSON.stringify(list) : "", proxy.wId); }
    function setAuto(on) { if (proxy) editor.setWidgetProperty("eraseAuto", on, proxy.wId); }
    property bool leaving: false
    // the bindings below have to let go before they are destroyed
    function done() { if (leaving) return; leaving = true; main.overlay = null; over.destroy(); }

    anchors.fill: parent
    z: 200000
    focus: true
    Component.onCompleted: forceActiveFocus()
    onProxyChanged: if (!proxy) done()
    // the editor's own Esc, arrow and delete shortcuts would act on the widget underneath
    Keys.onShortcutOverride: e => e.accepted = !(e.modifiers & Qt.ControlModifier)
    Keys.onEscapePressed: done()

    Binding { target: over.controls; property: "opacity"; value: 0; when: !over.leaving }
    Binding { target: over.editor.toolbar; property: "opacity"; value: 0; when: !over.leaving }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: w => w.accepted = true }

    Item {
        width: over.proxy ? over.proxy.wWidth : 0
        height: over.proxy ? over.proxy.wHeight : 0
        x: over.proxy ? over.proxy.x + (over.proxy.width - width) / 2 : 0
        y: over.proxy ? over.proxy.y + (over.proxy.height - height) / 2 : 0
        rotation: over.proxy ? over.proxy.wRotation : 0

        MouseArea {
            id: brush
            anchors.fill: parent
            readonly property var mask: over.proxy ? over.main.maskOf(over.proxy) : null
            property var stroke: null
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.BlankCursor

            function rounded(v) { return Math.round(v * 10000) / 10000; }
            onPressed: mouse => {
                let erase = over.restore === (mouse.button === Qt.RightButton);
                stroke = { e: erase ? 1 : 0, r: rounded(over.size / 2 / Math.sqrt(Math.max(1, width * height))), p: [rounded(mouse.x / width), rounded(mouse.y / height)] };
                if (mask) mask.live = Object.assign({}, stroke);
            }
            onPositionChanged: mouse => {
                if (!stroke) return;
                let p = stroke.p, n = p.length;
                if (Math.hypot(mouse.x - p[n - 2] * width, mouse.y - p[n - 1] * height) < Math.max(2, over.size * 0.08)) return;
                p.push(rounded(mouse.x / width), rounded(mouse.y / height));
                if (mask) mask.live = Object.assign({}, stroke);
            }
            onReleased: finish()
            onCanceled: finish()
            function finish() {
                if (!stroke) return;
                over.save(over.strokes().concat([stroke]));
                stroke = null;
                if (mask) mask.live = null;
            }
            onWheel: wheel => over.setSize(over.size * (wheel.angleDelta.y > 0 ? 1.12 : 1 / 1.12))

            Rectangle {
                visible: brush.containsMouse || brush.pressed
                width: over.size
                height: width
                radius: width / 2
                x: brush.mouseX - radius
                y: brush.mouseY - radius
                color: "transparent"
                border.width: 2
                border.color: over.restore ? ThemeBackend.green : ThemeBackend.mauve
                Rectangle { anchors.fill: parent; anchors.margins: 2; radius: width / 2; color: "transparent"; border.width: 1; border.color: ThemeBackend.crust }
            }
        }
    }

    component Tool: ClickButton {
        property bool on: false
        implicitHeight: over.s(36)
        horizontalPadding: over.s(14)
        cornerRadius: ThemeBackend.borderRadius
        textFontSize: over.s(12)
        accentColor: on ? ThemeBackend.mauve : ThemeBackend.surface0
        textColor: on ? ThemeBackend.crust : ThemeBackend.text
        Layout.alignment: Qt.AlignVCenter
    }
    component Note: Text {
        font.family: ThemeBackend.fontFamily
        font.pixelSize: over.s(12)
        font.bold: true
        color: ThemeBackend.text
        textFormat: Text.PlainText
    }

    Rectangle {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: over.s(24)
        anchors.horizontalCenter: parent.horizontalCenter
        width: rows.implicitWidth + over.s(16)
        height: rows.implicitHeight + over.s(16)
        radius: ThemeBackend.borderRadius + over.s(6)
        color: ThemeBackend.base
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        ColumnLayout {
            id: rows
            anchors.centerIn: parent
            spacing: over.s(6)

            RowLayout {
                visible: over.auto
                spacing: over.s(6)
                Layout.alignment: Qt.AlignHCenter
                readonly property bool distance: over.family === "depth" || !!(over.cut && over.family === "auto" && over.cut.info.used === "depth")
                id: autoRow

                Tool {
                    readonly property var order: ({ auto: "anime", anime: "photo", photo: "depth", depth: "auto" })
                    buttonText: over.plugin.t("finds").replace("{kind}", over.plugin.t("kind_" + over.family))
                    onClicked: if (over.cut) over.cut.setKind(order[over.family] || "auto")
                }
                Note { visible: autoRow.distance; text: over.plugin.t("near"); leftPadding: over.s(6) }
                Draggable {
                    id: reach
                    visible: autoRow.distance
                    property real held: -1
                    readonly property real current: over.cut && /^depth:\d+$/.test(over.cut.kind) ? Number(over.cut.kind.split(":")[1]) : (over.cut && over.cut.info.level) || 50
                    Layout.preferredWidth: over.s(150)
                    Layout.preferredHeight: over.s(16)
                    from: 0
                    to: 100
                    value: 50
                    onCurrentChanged: if (held < 0) value = current
                    Component.onCompleted: value = current
                    backgroundColor: ThemeBackend.surface1
                    accentColor: ThemeBackend.mauve
                    gradColor1: ThemeBackend.mauve
                    gradColor2: ThemeBackend.mauve
                    gradColor3: ThemeBackend.mauve
                    cornerRadius: ThemeBackend.borderRadius
                    handleSize: over.s(16)
                    showValueBubble: false
                    onMoved: v => { held = v; settle.restart(); }
                    Timer { id: settle; interval: 350; onTriggered: { let v = Math.round(reach.held); reach.held = -1; if (over.cut) over.cut.setKind("depth:" + v); } }
                }
                Note { visible: autoRow.distance; text: over.plugin.t("far"); rightPadding: over.s(6) }
                Note {
                    visible: text !== ""
                    leftPadding: over.s(6)
                    color: over.cut && over.cut.busy ? ThemeBackend.subtext0 : ThemeBackend.text
                    text: !over.cut ? "" : over.cut.busy ? over.plugin.t(over.cut.downloading ? "downloading" : "busy") : over.cut.error !== "" ? over.plugin.t("err_" + over.cut.error) : ""
                }
            }

            RowLayout {
                spacing: over.s(6)
                Layout.alignment: Qt.AlignHCenter
                Tool { buttonText: over.plugin.t("erase"); on: !over.restore; onClicked: over.restore = false }
                Tool { buttonText: over.plugin.t("restore"); on: over.restore; onClicked: over.restore = true }
                Tool { buttonText: over.plugin.t("auto"); on: over.auto; onClicked: over.setAuto(!over.auto) }
                Tool { buttonText: "−"; onClicked: over.setSize(over.size / 1.25) }
                Note { text: Math.round(over.size) + " px"; horizontalAlignment: Text.AlignHCenter; Layout.preferredWidth: over.s(52) }
                Tool { buttonText: "+"; onClicked: over.setSize(over.size * 1.25) }
                Tool { buttonText: over.plugin.t("undo"); onClicked: over.save(over.strokes().slice(0, -1)) }
                Tool { buttonText: over.plugin.t("reset"); onClicked: { over.save([]); if (over.auto) over.setAuto(false); } }
                Tool { buttonText: over.plugin.t("done"); on: true; onClicked: over.done() }
            }
        }
    }
}
