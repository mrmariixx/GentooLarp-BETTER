import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import QtQuick

// Wallpaper transitions. yin's own --trans transitions are broken on the CUDA
// decode path, so theme-switch drives this instead: `play <still> <effect> …`
// reveals the new wallpaper's first frame over the old one with a shader effect
// (shaders/wallfade.frag), theme-switch swaps yin underneath (it starts on that
// same frame), and `end` fades the still away to reveal the live video. The
// layers sit between yin (background) and windows.
Scope {
    id: fade

    // Effect name -> shader mode, and how long the reveal runs (ms).
    readonly property var effects: ({
        fade:   { mode: 0, ms: 650,  easing: Easing.OutCubic },
        circle: { mode: 1, ms: 950,  easing: Easing.InOutSine },
        ripple: { mode: 2, ms: 1200, easing: Easing.OutSine },
        burn:   { mode: 3, ms: 1400, easing: Easing.InOutSine },
        glitch: { mode: 4, ms: 850,  easing: Easing.Linear },
        wipe:   { mode: 5, ms: 950,  easing: Easing.InOutSine },
        pixel:  { mode: 6, ms: 1100, easing: Easing.InOutSine },
        paint:  { mode: 7, ms: 2400, easing: Easing.InOutSine }
    })

    property string source: ""
    property bool shown: false
    property string effect: "fade"
    property string lastRandom: ""
    property real seed: 0
    property point origin: Qt.point(-1, -1)   // global logical coords, -1 -1 = centre
    property color accent: "#c2477a"
    property color glow: "#ffe0ec"

    property real progress: 0      // reveal, 0 -> 1
    property real stillOpacity: 1       // fades the still out at the end
    property int loaded: 0         // screens whose still finished decoding

    readonly property bool idle: !shown && stillOpacity === 0
    readonly property bool ready: shown && progress >= 1

    onIdleChanged: if (idle) { source = ""; progress = 0 }

    NumberAnimation {
        id: revealAnim
        target: fade; property: "progress"; to: 1
    }
    NumberAnimation {
        id: outAnim
        target: fade; property: "stillOpacity"; to: 0
        duration: 280; easing.type: Easing.InOutQuad
    }

    function start(path, name) {
        if (name === "random") {
            const names = Object.keys(effects).filter(n => n !== "fade" && n !== lastRandom)
            name = names[Math.floor(Math.random() * names.length)]
            lastRandom = name
        }
        if (!effects[name]) name = "fade"
        revealAnim.stop(); outAnim.stop()
        effect = name
        seed = Math.random()
        progress = 0
        stillOpacity = 1
        loaded = 0
        // Clear first so the Image reloads even when the path repeats.
        source = ""
        source = path.startsWith("/") ? "file://" + path.split("/").map(encodeURIComponent).join("/") : path
        shown = true
    }

    // Called by each screen once its still is decoded; run when all are.
    function stillReady() {
        if (!shown) return
        loaded++
        if (loaded < Quickshell.screens.length || revealAnim.running) return
        const e = effects[effect]
        revealAnim.duration = e.ms
        revealAnim.easing.type = e.easing
        revealAnim.start()
    }

    IpcHandler {
        target: "wallfade"
        // Plain crossfade (kept for older callers).
        function begin(path: string): void { fade.start(path, "fade") }
        // effect: fade|circle|ripple|burn|glitch|wipe|pixel|paint|random. x/y: global
        // logical point the circle/ripple grow from (-1 -1 = screen centre).
        function play(path: string, effect: string, accent: string, glow: string, x: real, y: real): void {
            fade.accent = accent
            fade.glow = glow
            fade.origin = Qt.point(x, y)
            fade.start(path, effect)
        }
        function end(): void {
            fade.shown = false
            revealAnim.complete()
            outAnim.start()
        }
        // theme-switch polls this before touching yin.
        function isReady(): bool { return fade.ready }
        function current(): string { return fade.effect }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: layer
            required property var modelData
            screen: modelData

            visible: fade.source !== ""
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.namespace: "wallfade"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}
            color: "transparent"

            Image {
                id: still
                anchors.fill: parent
                visible: false
                source: fade.source
                asynchronous: true
                autoTransform: true
                cache: false
                fillMode: Image.PreserveAspectCrop
                // Decode at the monitor's size, not the 4K source size.
                sourceSize: Qt.size(layer.width, layer.height)
                smooth: true
                // Start once the frame is decoded, never on a blank layer.
                onStatusChanged: if (status === Image.Ready) fade.stillReady()
                    else if (status === Image.Error) fade.stillReady()
            }

            ShaderEffect {
                anchors.fill: parent
                visible: still.status === Image.Ready
                opacity: fade.stillOpacity
                property var source: still
                property real progress: fade.progress
                property real mode: fade.effects[fade.effect].mode
                property real seed: fade.seed
                property size dims: Qt.size(width, height)
                property point origin: {
                    const o = fade.origin
                    if (o.x === -1 && o.y === -1 || width <= 0) return Qt.point(0.5, 0.5)
                    return Qt.point(Math.max(0, Math.min(1, (o.x - layer.modelData.x) / width)),
                                    Math.max(0, Math.min(1, (o.y - layer.modelData.y) / height)))
                }
                property color accent: fade.accent
                property color glow: fade.glow
                fragmentShader: Qt.resolvedUrl("shaders/wallfade.frag.qsb")
            }
        }
    }
}
