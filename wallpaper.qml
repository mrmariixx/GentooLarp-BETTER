// The wallpaper: a picture or a looping video behind everything, on every screen. A program of
// its own, so that a restart of the bar doesn't touch it. theme-picker/themes.py starts it and
// tells it what to show; it stops drawing while nobody can see it.
// Nothing is ever encoded here: without this Qt starts the hardware encoders just to look
//@ pragma Env QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=,
//@ pragma Env QSG_RENDER_LOOP=threaded

import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: root
    property string path: ""
    property bool paused: false          // game mode: stands still
    property int waiting: 0              // screens still loading
    function link(p) { return "file://" + p.split("/").map(encodeURIComponent).join("/") }
    readonly property bool moving: /\.(mp4|mkv|webm|mov|gif)$/i.test(path)
    // Switched off in the performance center: the video's first frame instead, and no player at all
    readonly property bool frozen: moving && !ShellConfig.liveWallpaper && still !== ""
    // While that frame is looked for, a video that is playing goes on, but none is started for it
    readonly property bool video: moving && !frozen && (ShellConfig.liveWallpaper || stillMissing || played)
    property bool stillMissing: false
    property bool played: false          // Qt Multimedia is loaded, and stays so until this program ends
    property string still: ""
    readonly property bool wantStill: moving && !ShellConfig.liveWallpaper
    onWantStillChanged: Qt.callLater(findStill)
    onPathChanged: { still = ""; stillMissing = false; Qt.callLater(findStill) }
    function findStill() { if (wantStill && still === "") { stills.wanted = path; stills.running = false; stills.running = true } }
    Process {
        id: stills
        property string wanted: ""
        command: ["python3", Quickshell.shellPath("theme-picker/themes.py"), "still", root.path]
        stdout: StdioCollector { onStreamFinished: { if (stills.wanted !== root.path) return; root.still = text.trim(); root.stillMissing = root.still === "" } }
    }

    // Switched off after playing: a fresh one of these takes over, which never loaded the player
    Timer {
        interval: 1500
        running: root.frozen && root.played && root.waiting <= 0 && !Quickshell.env("GENTOOLARP_STILL")     // once, never in turns
        onTriggered: Quickshell.execDetached(["sh", "-c", 'GENTOOLARP_STILL=1 qs -d -p "$1"; sleep 2; kill -TERM "$2"', "sh", Quickshell.shellPath("wallpaper.qml"), String(Quickshell.processId)])
    }

    function show(p) {
        if (p === path) return
        waiting = p ? Quickshell.screens.length : 0
        path = p
        late.restart()
    }
    // a screen unplugged while loading, or a file that never shows, holds nobody up for longer
    Timer { id: late; interval: 5000; onTriggered: root.waiting = 0 }
    FileView {
        path: Quickshell.env("HOME") + "/.cache/theme/wallpaper"
        blockLoading: true
        printErrors: false
        Component.onCompleted: Qt.callLater(() => root.show(text().trim()))      // after the settings are read
    }
    IpcHandler {
        target: "wallpaper"
        function open(path: string): void { root.show(path) }      // "show" is taken by qs ipc itself
        function ready(): bool { return root.waiting <= 0 }
        function pid(): int { return Quickshell.processId }
        function pause(on: bool): void { root.paused = on }
        function quit(): void { Qt.quit() }
    }

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            readonly property var monitor: Hyprland.monitorFor(modelData)
            readonly property bool covered: root.paused || (monitor?.activeWorkspace?.hasFullscreen ?? false)
            property string counted: ""
            function arrived() { if (counted === root.path) return; counted = root.path; root.waiting-- }
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "gentoolarp-wallpaper"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}
            color: "black"

            Image {
                anchors.fill: parent
                visible: !root.video
                source: root.frozen ? root.link(root.still) : root.path && !root.moving ? root.link(root.path) : ""
                sourceSize: Qt.size(win.width * win.modelData.devicePixelRatio, win.height * win.modelData.devicePixelRatio)
                asynchronous: true
                autoTransform: true         // photos lie on their side otherwise
                retainWhileLoading: true
                fillMode: Image.PreserveAspectCrop
                onStatusChanged: if (source != "" && (status === Image.Ready || status === Image.Error)) win.arrived()
            }
            // Only there for a video: Qt Multimedia and a player that has nothing to do still take ~40 MB.
            Loader {
                id: movie
                anchors.fill: parent
                active: root.video
                onActiveChanged: if (active) begin()
                Component.onCompleted: if (active) begin()
                onLoaded: root.played = true
                function begin() { setSource("WallpaperVideo.qml", { source: Qt.binding(() => root.video ? root.link(root.path) : ""), covered: Qt.binding(() => win.covered), counted: Qt.binding(() => win.counted === root.path) }) }
                Connections { target: movie.item; function onArrived() { win.arrived() } }
            }
        }
    }
}
