import QtQuick
import QtMultimedia

// The looping video of wallpaper.qml. In a file of its own: whoever has a picture never loads Qt Multimedia.
VideoOutput {
    id: out
    property string source: ""
    property bool covered: false         // nobody can see it
    property bool counted: false         // it was shown already
    signal arrived()

    fillMode: VideoOutput.PreserveAspectCrop
    Connections {
        target: out.videoSink
        function onVideoFrameChanged() {
            // a picture saved as .gif never gets past 0
            if (!out.counted && (player.position > 0 || player.duration < 200 && out.loaded)) out.arrived()
        }
    }
    MediaPlayer {
        id: player
        source: out.source
        videoOutput: out
        loops: MediaPlayer.Infinite
        onErrorOccurred: (e, text) => { console.warn("wallpaper:", text); out.arrived() }
        onSourceChanged: out.play()
    }
    // paused before it began: there is nothing to wait for
    readonly property bool loaded: [MediaPlayer.LoadedMedia, MediaPlayer.BufferedMedia, MediaPlayer.EndOfMedia].includes(player.mediaStatus)
    readonly property bool settled: covered && loaded && player.source != ""
    onSettledChanged: if (settled) arrived()
    onCoveredChanged: play()
    Component.onCompleted: play()
    function play() { if (player.source != "") covered ? player.pause() : player.play() }
}
