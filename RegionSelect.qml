import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

// Frozen-screen picker for scripts/screenshot. The script grabs every
// monitor with grim the moment the key is pressed; this shows those stills
// full screen and frosts them. Hovering lifts the window under the cursor (or the
// whole monitor over empty space) out of the frost, a click takes it, a drag takes
// a region. The pick is cut from the still at the monitor's own resolution.
Scope {
    id: sel

    property bool active: false
    property string prefix: ""           // <cache>/freeze-<stamp>; stills are <prefix>-<monitor>.ppm
    property var monitors: []
    property var clients: []
    property var cursor: ({ x: 0, y: 0 }) // global, when the key was pressed
    property string hotScreen: ""        // monitor under the cursor
    property bool busy: false
    property bool hold: false            // the bar is animating; tearing down now would drop its frames

    property bool pressing: false        // a selection is being held on some monitor
    signal captured(string path)
    signal dropSelection()               // Esc mid-selection: back to just after the shot
    signal takeHover()                   // Enter: the keyboard may be on another monitor than the pointer

    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    readonly property color accent: Qt.hsla(base.hslHue, base.hslSaturation, Math.max(base.hslLightness, 0.6), 1)
    readonly property color tint: Theme.colors.bgDark ?? "#000000"

    property bool settled: false         // the stills are up and the frost is coming in
    property bool melting: false         // cancelled: the frost thaws back into the live screen

    // 0 = the plain still (looks just like the live screen), 1 = frosted.
    Spring { id: reveal; target: 0; omega: sel.active ? 11 : 14; zeta: 1 }
    // After a pick the picker fades as the frost thaws, so the bar's morph into the
    // editor shows through. After a cancel it stays until the thaw is done: the
    // still is then identical to the live screen, so dropping it can't be seen.
    Spring {
        id: presence
        target: sel.active || (sel.melting && reveal.value > 0.015) ? 1 : 0
        omega: sel.melting ? 60 : 17
        zeta: 1
    }
    // Unmapping the layers and freeing the stills costs a frame or two, so the
    // invisible picker lingers until the bar's morph into the editor has settled.
    readonly property bool fading: active || presence.value > 0.01
    onFadingChanged: if (!fading) teardown.restart()
    readonly property bool shown: fading || teardown.running
    onShownChanged: if (!shown) prefix = ""
    // The first frames upload the stills (~70ms of stalls); they look just like the
    // live screen, so the frost waits until that's done.
    Timer {
        id: frostIn
        interval: 90
        onTriggered: if (sel.active) {
            sel.settled = true
            reveal.target = 1
        }
    }
    Timer {
        id: teardown
        interval: 900
        repeat: true
        onTriggered: if (!sel.hold) stop()
    }
    // No still came up on any monitor (grim failed, the disk is full, the monitor went
    // away): without a window there is no Esc either, so give up by itself.
    property int lit: 0
    Timer {
        interval: 3000
        running: sel.active && sel.lit === 0
        onTriggered: sel.cancel()
    }

    FileView {
        id: info
        blockLoading: true
        printErrors: false
    }

    function start(p) {
        if (active || busy) return false
        teardown.stop()
        prefix = ""
        info.path = ""
        info.path = p + ".json"
        var data
        try {
            data = JSON.parse(info.text())
        } catch (e) {
            return false
        }
        monitors = data.monitors
        clients = data.clients
        const c = cursor = data.cursor
        const m = monitors.find(m => {
            const turned = m.transform % 2 === 1    // Hyprland gives the size before rotation
            return c.x >= m.x && c.y >= m.y && c.x < m.x + (turned ? m.height : m.width) / m.scale
                && c.y < m.y + (turned ? m.width : m.height) / m.scale
        })
        hotScreen = m ? m.name : ""
        active = true
        settled = false
        melting = false
        presence.snap()
        prefix = p
        return true
    }
    function cancel() {
        if (!active) return
        pressing = false
        melting = true
        active = false
        reveal.target = 0
        cleanup.command = ["sh", "-c", 'rm -f "$1"-*.ppm "$1".json', "sh", prefix]
        cleanup.running = true
    }
    // rect is in the still's pixels.
    function finish(name, rect) {
        if (!active) return
        pressing = false
        melting = false
        active = false
        reveal.target = 0
        busy = true
        const out = prefix.replace(/freeze-([^/]*)$/, "shot-$1") + ".ppm"
        const geometry = rect.width + "x" + rect.height + "+" + rect.x + "+" + rect.y
        crop.out = out
        crop.command = ["sh", "-c", 'magick "$1-$2.ppm" -crop "$3" +repage "$4"; s=$?; rm -f "$1"-*.ppm "$1".json; [ $s -eq 0 ] || rm -f "$4"; exit $s',
                        "sh", prefix, name, geometry, out]
        crop.running = true
    }

    Process {
        id: crop
        property string out
        onExited: code => {
            sel.busy = false
            if (code === 0) sel.captured(out)
        }
    }
    Process { id: cleanup }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            readonly property var mon: sel.monitors.find(m => m.name === modelData.name) ?? null
            readonly property bool ready: still.status === Image.Ready
            readonly property bool hot: sel.hotScreen === modelData.name
            // The monitor's logical size; the window's own size is 0 until the surface is configured.
            readonly property real sw: modelData.width
            readonly property real sh: modelData.height
            // Still pixels per logical pixel.
            readonly property real ratio: still.implicitWidth / Math.max(1, sw)

            visible: sel.shown && sel.prefix !== "" && mon !== null && ready
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "shotfreeze"
            WlrLayershell.keyboardFocus: sel.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            color: "transparent"
            mask: sel.active ? null : empty
            Region { id: empty }
            Binding { target: win.contentItem; property: "opacity"; value: presence.value }

            // Lift off once the still is up; the still can land before or after the picker starts.
            readonly property bool live: ready && sel.active && mon !== null
            property bool counted: false
            function count(on) {
                if (counted === on) return
                counted = on
                sel.lit += on ? 1 : -1
            }
            Component.onDestruction: count(false)
            onLiveChanged: count(live), live && begin()
            function begin() {
                held = false            // a press cut off by the end of the last pick
                dragging = false
                pointer = initialPointer()
                hover = windowAt(pointer)
                snapBox()
                frostIn.restart()
                keys.forceActiveFocus()
            }

            // Pointer, hover pick and drag, in this monitor's logical pixels.
            property point pointer: Qt.point(sw / 2, sh / 2)
            property rect hover: Qt.rect(0, 0, sw, sh)
            property bool dragging: false
            property bool held: false            // this monitor has the press
            property point pressAt
            property rect dragRect
            // Until the frost starts the box waits as a point in the middle of the hover
            // pick, then grows out of it in one motion.
            readonly property rect seed: Qt.rect(hover.x + hover.width / 2, hover.y + hover.height / 2, 0, 0)
            readonly property rect box: !sel.settled ? seed : dragging ? dragRect : hover

            function initialPointer() {
                return hot ? Qt.point(sel.cursor.x - mon.x, sel.cursor.y - mon.y) : Qt.point(sw / 2, sh / 2)
            }
            // Topmost window on this monitor's visible workspaces under p; the whole monitor otherwise.
            function windowAt(p) {
                const full = Qt.rect(0, 0, sw, sh)
                if (!mon) return full
                const gx = mon.x + p.x, gy = mon.y + p.y
                const shown = [mon.activeWorkspace?.id, mon.specialWorkspace?.id].filter(id => id)
                const hits = sel.clients.filter(c => c.mapped && !c.hidden && shown.includes(c.workspace.id)
                    && gx >= c.at[0] && gy >= c.at[1] && gx < c.at[0] + c.size[0] && gy < c.at[1] + c.size[1])
                if (!hits.length) return full
                const special = mon.specialWorkspace?.id
                hits.sort((a, b) => (b.workspace.id === special) - (a.workspace.id === special)
                    || (b.fullscreen > 0) - (a.fullscreen > 0)
                    || b.floating - a.floating
                    || a.focusHistoryID - b.focusHistoryID)
                const c = hits[0]
                const x = Math.max(0, c.at[0] - mon.x), y = Math.max(0, c.at[1] - mon.y)
                return Qt.rect(x, y, Math.min(sw, c.at[0] - mon.x + c.size[0]) - x,
                               Math.min(sh, c.at[1] - mon.y + c.size[1]) - y)
            }
            // The box glides back to the hover pick; the rest of this press does nothing.
            Connections {
                target: sel
                function onTakeHover() { if (win.hot) win.take(win.hover) }
                function onDropSelection() {
                    if (!win.held) return
                    win.held = false
                    win.dragging = false
                    sel.pressing = false
                    win.hover = win.windowAt(win.pointer)
                }
            }
            function snapBox() {
                bx.snap(); by.snap(); bw.snap(); bh.snap()
            }
            function take(r) {
                // Round outwards to whole still pixels (110 * 1.1 is a hair over 121).
                const x0 = Math.max(0, Math.floor(r.x * ratio + 0.01)), y0 = Math.max(0, Math.floor(r.y * ratio + 0.01))
                const x1 = Math.min(still.implicitWidth, Math.ceil((r.x + r.width) * ratio - 0.01))
                const y1 = Math.min(still.implicitHeight, Math.ceil((r.y + r.height) * ratio - 0.01))
                if (x1 - x0 < 2 || y1 - y0 < 2) return
                sel.finish(modelData.name, Qt.rect(x0, y0, x1 - x0, y1 - y0))
            }

            // The lifted box glides between windows and follows a drag exactly.
            Spring { id: bx; target: win.box.x; omega: 26; zeta: 0.92 }
            Spring { id: by; target: win.box.y; omega: 26; zeta: 0.92 }
            Spring { id: bw; target: win.box.width; omega: 26; zeta: 0.92 }
            Spring { id: bh; target: win.box.height; omega: 26; zeta: 0.92 }
            Spring { id: lift; target: win.hot && (sel.active && sel.settled || sel.melting) ? 1 : 0; omega: 60; zeta: 1 }   // in at once: the box itself is the entrance

            Image {
                id: still
                anchors.fill: parent
                source: sel.prefix !== "" && win.mon ? "file://" + sel.prefix + "-" + win.modelData.name + ".ppm" : ""
                asynchronous: true
                smooth: true
            }
            MultiEffect {
                anchors.fill: parent
                source: still
                autoPaddingEnabled: false
                blurEnabled: true
                blurMax: 48
                blur: reveal.value
                saturation: -0.25 * reveal.value
                brightness: -0.12 * reveal.value
                // Never fully 0: drawn (invisibly) from the first frame, so its buffers
                // are set up while the stills load rather than as the frost starts.
                opacity: Math.max(0.004, Math.min(1, reveal.value * 4))
            }
            Rectangle {
                anchors.fill: parent
                color: sel.tint
                opacity: 0.35 * reveal.value
            }

            Item {
                id: lifted
                x: bx.value; y: by.value
                width: Math.max(0, bw.value); height: Math.max(0, bh.value)
                opacity: Math.max(0.004, lift.value)   // pre-drawn too, see the frost

                // Depth below, a faint glow of the theme around it.
                RectangularShadow {
                    anchors.fill: parent
                    blur: 48
                    spread: 4
                    color: Qt.rgba(0, 0, 0, 0.55 * reveal.value)
                }
                RectangularShadow {
                    anchors.fill: parent
                    blur: 18
                    color: Qt.rgba(sel.accent.r, sel.accent.g, sel.accent.b, 0.35 * reveal.value)
                }
                Item {
                    anchors.fill: parent
                    clip: true
                    Image {
                        x: -lifted.x; y: -lifted.y
                        width: win.width; height: win.height
                        source: still.source
                        smooth: true
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -1
                    color: "transparent"
                    border.width: 1
                    border.color: Qt.rgba(sel.accent.r, sel.accent.g, sel.accent.b, 0.55)
                }
                // Corner brackets
                Repeater {
                    model: 4
                    Item {
                        required property int index
                        readonly property bool atRight: index % 2 === 1
                        readonly property bool atBottom: index >= 2
                        readonly property real arm: Math.min(18, lifted.width / 2, lifted.height / 2) * reveal.value
                        // They glide in onto the box as the frost settles, and back out on exit.
                        readonly property real gap: 2 + 14 * (1 - reveal.value)
                        x: atRight ? lifted.width + gap - width : -gap
                        y: atBottom ? lifted.height + gap - height : -gap
                        opacity: Math.min(1, reveal.value * 1.5)
                        width: arm; height: arm
                        Rectangle {
                            width: parent.width; height: 3; radius: 1.5
                            y: parent.atBottom ? parent.height - 3 : 0
                            color: sel.accent
                        }
                        Rectangle {
                            width: 3; height: parent.height; radius: 1.5
                            x: parent.atRight ? parent.width - 3 : 0
                            color: sel.accent
                        }
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                enabled: sel.active
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.CrossCursor
                onPositionChanged: mouse => {
                    sel.hotScreen = win.modelData.name
                    win.pointer = Qt.point(mouse.x, mouse.y)
                    if (!win.held) {
                        win.hover = win.windowAt(win.pointer)
                        return
                    }
                    const p = win.pressAt
                    const x = Math.max(0, Math.min(win.width, mouse.x)), y = Math.max(0, Math.min(win.height, mouse.y))
                    if (!win.dragging && Math.hypot(x - p.x, y - p.y) < 5) return
                    win.dragging = true
                    win.dragRect = Qt.rect(Math.min(p.x, x), Math.min(p.y, y), Math.abs(x - p.x), Math.abs(y - p.y))
                    win.snapBox()
                }
                onPressed: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        sel.cancel()
                        return
                    }
                    sel.hotScreen = win.modelData.name
                    win.pressAt = Qt.point(mouse.x, mouse.y)
                    win.dragging = false
                    win.held = true
                    sel.pressing = true
                }
                onReleased: mouse => {
                    if (mouse.button !== Qt.LeftButton || !win.held) return
                    win.held = false
                    sel.pressing = false
                    win.take(win.dragging ? win.dragRect : win.hover)
                    win.dragging = false
                }
            }

            Item {
                id: keys
                focus: true
                Keys.onPressed: event => {
                    event.accepted = true
                    switch (event.key) {
                    case Qt.Key_Escape: sel.pressing ? sel.dropSelection() : sel.cancel(); break
                    case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: sel.takeHover(); if (sel.active) win.take(win.hover); break
                    default: event.accepted = false
                    }
                }
            }
        }
    }
}
