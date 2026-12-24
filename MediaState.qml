import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

// What is playing, for the bar's media island: MPRIS players first, mpd (which
// has no MPRIS bridge) through mpc. Picks the player the same way the lock
// screen does (LockContext), and adds times, seeking and mpd cover art.
Scope {
    id: root

    // Whether the position is on show; hidden, nothing needs to keep it going.
    property bool watched: true

    // The player that is playing, or else the one that played last, so pausing
    // does not make the controller jump to another player.
    readonly property var playingPlayer: Mpris.players.values.find(p => p.isPlaying) ?? null
    property var lastPlayer: null
    onPlayingPlayerChanged: if (playingPlayer) {
        lastPlayer = playingPlayer
        mpdLast = false
    }
    readonly property var player: playingPlayer
        ?? (Mpris.players.values.includes(lastPlayer) ? lastPlayer : Mpris.players.values[0])
        ?? null

    property string mpdState: ""    // "playing", "paused" or ""
    property string mpdTitle: ""
    property string mpdArtist: ""
    property string mpdFile: ""
    property string mpdArt: ""
    property real mpdElapsed: 0
    property real mpdTotal: 0

    // Whether mpd was the last thing playing, so pausing it does not hand the
    // island to some other paused player (a browser tab).
    // Kept in a file, so a reloaded bar or a fresh lock screen knows it too.
    property bool mpdLast: false
    readonly property bool mpdPlaying: mpdState === "playing" && !playingPlayer
    onMpdPlayingChanged: if (mpdPlaying) mpdLast = true
    onMpdLastChanged: if (sourceFile.loaded) {
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf %s "$2" > "$1/source"', "source", coverDir, mpdLast ? "mpd" : "mpris"])
    }
    FileView {
        id: sourceFile
        property bool loaded: false
        path: root.coverDir + "/source"
        printErrors: false
        onLoaded: {
            loaded = true
            if (!root.playingPlayer && !root.mpdPlaying) root.mpdLast = text().trim() === "mpd"
        }
        onLoadFailed: loaded = true
    }
    readonly property bool useMpd: mpdState === "playing" ? !playingPlayer
        : (mpdState === "paused" && !playingPlayer && (mpdLast || !player))
    readonly property bool active: useMpd || player !== null
    readonly property bool playing: useMpd ? mpdState === "playing" : (player?.isPlaying ?? false)
    readonly property string title: oneLine(useMpd ? mpdTitle : (player?.trackTitle || player?.identity || ""))
    readonly property string artist: oneLine(useMpd ? mpdArtist : (player?.trackArtist ?? ""))
    readonly property string art: useMpd ? mpdArt : picture(player?.trackArtUrl ?? "")
    // (browsers give a live stream the largest number there is)
    readonly property real length: useMpd ? mpdTotal
        : (player && player.lengthSupported && player.length > 0 && player.length < 1e7 ? player.length : 0)
    readonly property real position: useMpd ? mpdElapsed : (player ? positionOf(player) : 0)
    readonly property real progress: length > 0 ? Math.max(0, Math.min(1, position / length)) : 0
    readonly property bool canSeek: length > 0 && (useMpd || (player?.canSeek ?? false))

    function positionOf(p) {
        const at = p.positionSupported ? Math.max(0, p.position) : 0
        return length > 0 ? Math.min(length, at) : at
    }
    function oneLine(text) { return text.replace(/[\r\n\u2028\u2029]+/g, " ") }
    // Any program can name a picture: only files, web pictures and inline ones.
    function picture(url) {
        if (url.startsWith("/")) return "file://" + url
        return /^(file|https?|data):/i.test(url) ? url : ""
    }

    // Play/pause with a quick volume fade (~180ms out, ~220ms in), so the
    // music never cuts in or out abruptly. Only the player's own volume moves,
    // never the system's.
    function toggle() {
        if (!useMpd && (fade.running || !player?.canTogglePlaying)) return
        if (playing) {
            stopping = true
            stoppingTimeout.restart()
        }
        if (useMpd) Quickshell.execDetached(["sh", "-c", mpdFadeScript, "fade"])
        else if (player.volumeSupported && player.canControl && player.volume > 0) fade.begin(player)
        else player.togglePlaying()
    }
    // Set from the moment pause is pressed until the player reports it, so the
    // equalizer can start falling while the fade-out still plays.
    property bool stopping: false
    onPlayingChanged: stopping = false
    Timer {
        id: stoppingTimeout
        interval: 1500
        onTriggered: root.stopping = false
    }
    // mpd: the script runs on its own (a bar reload can't strand the volume
    // low), decides the direction from mpd's state, and a lock drops presses
    // that land mid-fade, so it never reads a half-faded volume as the level.
    readonly property string mpdFadeScript:
        'exec 9>"${XDG_RUNTIME_DIR:-/tmp}/quickshell-media-fade.lock"; flock -n 9 || exit 0; ' +
        'v=$(mpc volume | grep -o "[0-9]\\+"); ' +
        '[ -n "$v" ] && [ "$v" -gt 0 ] || exec mpc -q toggle; ' +
        'trap \'mpc -q volume "$v"\' EXIT; trap "exit 1" INT TERM HUP; ' +
        'if [ "$(mpc status %state%)" = playing ]; then ' +
        '  for f in 75 50 30 15 5; do mpc -q volume $((v * f / 100)); sleep 0.03; done; mpc -q pause; ' +
        'else ' +
        '  mpc -q volume 0; mpc -q play; for f in 10 25 45 70 90; do sleep 0.04; mpc -q volume $((v * f / 100)); done; ' +
        'fi'
    // MPRIS players: the same ramp on the player's volume.
    Timer {
        id: fade
        property var target: null
        property real base: 1
        property bool fadeIn: false
        property int step: 0
        readonly property var outSteps: [0.75, 0.5, 0.3, 0.15, 0.05]
        readonly property var inSteps: [0.1, 0.25, 0.45, 0.7, 0.9]
        interval: fadeIn ? 40 : 30
        repeat: true
        function begin(p) {
            target = p
            base = p.volume
            fadeIn = !p.isPlaying
            step = 0
            if (fadeIn) {
                p.volume = 0
                p.play()
            }
            start()
        }
        onTriggered: {
            // The player can go away mid-fade.
            if (!target || !Mpris.players.values.includes(target)) {
                stop()
                return
            }
            const steps = fadeIn ? inSteps : outSteps
            if (step < steps.length) {
                target.volume = base * steps[step++]
                return
            }
            stop()
            if (!fadeIn) target.pause()
            target.volume = base
        }
    }
    // A reload mid-fade must not leave the player quiet.
    Component.onDestruction: if (fade.running && fade.target && Mpris.players.values.includes(fade.target)) fade.target.volume = fade.base
    function next() {
        if (useMpd) Quickshell.execDetached(["mpc", "-q", "next"])
        else if (player?.canGoNext) player.next()
    }
    function prev() {
        if (useMpd) Quickshell.execDetached(["mpc", "-q", "prev"])
        else if (player?.canGoPrevious) player.previous()
    }
    // Jump to a fraction of the track.
    function seekTo(fraction) {
        if (!canSeek) return
        const target = Math.max(0, Math.min(length - 0.5, fraction * length))
        if (useMpd) {
            mpdElapsed = target
            mpdAsked = Date.now()
            Quickshell.execDetached(["mpc", "-q", "seek", String(Math.round(target))])
        } else {
            player.position = target
        }
    }
    function seekBy(seconds) {
        refresh()       // the position is up to a second old
        if (length > 0) seekTo((position + seconds) / length)
    }

    function seconds(clock) {
        return clock.split(":").reduce((total, part) => total * 60 + (parseInt(part) || 0), 0)
    }
    function clock(secs) {
        const s = Math.max(0, Math.floor(secs))
        const h = Math.floor(s / 3600)
        const m = Math.floor(s / 60) % 60
        const pad = n => (n < 10 ? "0" : "") + n
        return h > 0 ? h + ":" + pad(m) + ":" + pad(s % 60) : m + ":" + pad(s % 60)
    }

    // Bring the position up to date now.
    property double mpdAsked: 0         // when mpdElapsed was right
    function refresh() {
        if (!useMpd) player?.positionChanged()
        else if (playing) {
            const passed = Math.floor((Date.now() - mpdAsked) / 1000)
            if (passed < 1) return
            mpdElapsed = mpdTotal > 0 ? Math.min(mpdTotal, mpdElapsed + passed) : mpdElapsed + passed
            mpdAsked += passed * 1000
        }
    }

    Process {
        id: mpdQuery
        running: true
        command: ["sh", "-c", "mpc status '%state%\\n%currenttime%\\n%totaltime%' 2>/dev/null && mpc current -f '%title%\\n%artist%\\n%file%'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n")
                const state = lines[0].trim()
                root.mpdState = state === "playing" || state === "paused" ? state : ""
                root.mpdElapsed = root.seconds(lines[1] ?? "")
                root.mpdAsked = Date.now()
                root.mpdTotal = root.seconds(lines[2] ?? "")
                root.mpdTitle = lines[3] || (lines[5] ?? "").replace(/^.*\//, "")
                root.mpdArtist = lines[4] ?? ""
                const file = lines[5] ?? ""
                if (file !== root.mpdFile) {
                    root.mpdFile = file
                    root.mpdArt = ""
                    root.fetchCover()
                }
            }
        }
    }
    Process {
        id: mpdEvents
        property double since: 0
        running: true
        command: ["mpc", "idleloop", "player"]
        stdout: SplitParser { onRead: mpdQuery.running = true }
        onStarted: since = Date.now()
        // mpd stopped, or isn't up yet: look again later, and whenever the player is opened.
        onExited: {
            const lost = Date.now() - since > 5000
            if (lost) mpdQuery.running = true
            mpdAgain.interval = lost ? 3000 : 60000
            mpdAgain.start()
        }
    }
    Timer {
        id: mpdAgain
        onTriggered: {
            mpdEvents.running = true
            mpdQuery.running = true
        }
    }
    onWatchedChanged: if (watched && mpdAgain.running) {
        mpdAgain.stop()
        mpdAgain.triggered()
    }
    // Positions are not pushed by either source, so tick them while playing.
    Timer {
        interval: 1000
        repeat: true
        running: root.playing && root.watched
        onTriggered: {
            if (root.useMpd) mpdQuery.running = true
            else if (root.player) root.player.positionChanged()
        }
    }

    // mpd's cover: the picture embedded in the file, else the folder's cover.
    // One file per track (a new name, so the Image reloads); older ones go.
    readonly property string coverDir: Quickshell.env("HOME") + "/.cache/quickshell-media"
    readonly property string coverScript:
        'mkdir -p "$2" || exit 1; key=$(printf %s "$1" | md5sum | cut -c1-16); out="$2/cover-$key"; ' +
        'if [ ! -s "$out" ]; then mpc -q readpicture "$1" > "$out.part" 2>/dev/null; ' +
        '[ -s "$out.part" ] || mpc -q albumart "$1" > "$out.part" 2>/dev/null; ' +
        'if [ -s "$out.part" ]; then mv "$out.part" "$out"; else rm -f "$out.part"; fi; fi; ' +
        'find "$2" -maxdepth 1 -name "cover-*" ! -name "cover-$key" -delete; [ -s "$out" ] && printf %s "$out"'
    function fetchCover() {
        if (mpdFile === "" || coverQuery.running) return
        coverQuery.command = ["sh", "-c", coverScript, "cover", mpdFile, coverDir]
        coverQuery.running = true
    }
    Process {
        id: coverQuery
        // A track that changed during a fetch gets its own fetch afterwards.
        onExited: if (command[4] !== root.mpdFile) root.fetchCover()
        stdout: StdioCollector {
            onStreamFinished: {
                const path = text.trim()
                // A newer track may have started while this one was fetched.
                if (path !== "" && coverQuery.command[4] === root.mpdFile) root.mpdArt = "file://" + path
            }
        }
    }
}
