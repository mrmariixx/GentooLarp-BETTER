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
import QtMultimedia

ShellRoot {
    id: root
    property string path: ""
    property bool paused: false          // game mode: stands still
    property int waiting: 0              // screens still loading
    function link(p) { return "file://" + p.split("/").map(encodeURIComponent).join("/") }
    readonly property bool video: /\.(mp4|mkv|webm|mov|gif)$/i.test(path)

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
        Component.onCompleted: root.show(text().trim())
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
                source: root.path && !/\.(mp4|mkv|webm|mov|gif)$/i.test(root.path) ? root.link(root.path) : ""
                sourceSize: Qt.size(win.width * win.modelData.devicePixelRatio, win.height * win.modelData.devicePixelRatio)
                asynchronous: true
                autoTransform: true         // photos lie on their side otherwise
                retainWhileLoading: true
                fillMode: Image.PreserveAspectCrop
                onStatusChanged: if (source != "" && (status === Image.Ready || status === Image.Error)) win.arrived()
            }
            // Only there for a video: a player that has nothing to do still takes ~40 MB.
            Loader {
                anchors.fill: parent
                active: root.video
                sourceComponent: VideoOutput {
                    id: out
                    readonly property bool covered: win.covered
                    fillMode: VideoOutput.PreserveAspectCrop
                    Connections {
                        target: out.videoSink
                        function onVideoFrameChanged() {
                            // a picture saved as .gif never gets past 0
                            if (win.counted !== root.path && (player.position > 0 || player.duration < 200 && out.loaded)) win.arrived()
                        }
                    }
                    MediaPlayer {
                        id: player
                        source: root.video ? root.link(root.path) : ""
                        videoOutput: out
                        loops: MediaPlayer.Infinite
                        onErrorOccurred: (e, text) => { console.warn("wallpaper:", text); win.arrived() }
                        onSourceChanged: out.play()
                    }
                    // paused before it began: there is nothing to wait for
                    readonly property bool loaded: [MediaPlayer.LoadedMedia, MediaPlayer.BufferedMedia, MediaPlayer.EndOfMedia].includes(player.mediaStatus)
                    readonly property bool settled: covered && loaded && player.source != ""
                    onSettledChanged: if (settled) win.arrived()
                    onCoveredChanged: play()
                    Component.onCompleted: play()
                    function play() { if (player.source != "") covered ? player.pause() : player.play() }
                }
            }
        }
    }
}
