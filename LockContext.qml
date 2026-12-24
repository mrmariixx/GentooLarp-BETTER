import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam

// State shared by the lock surfaces on every monitor: the typed password, the
// PAM conversation that checks it, the media being played and the notifications
// that arrived since locking.
Scope {
    id: root

    signal failed()

    property string text: ""
    property bool checking: false
    // Set only after PAM accepts the password; lock.qml then plays the exit and unlocks.
    property bool leaving: false

    function submit() {
        if (text === "" || checking || leaving) return
        checking = true
        if (!pam.start()) reject()
    }

    function reject() {
        if (!checking) return   // a failure can be reported twice
        checking = false
        text = ""
        failed()
        tallyQuery.running = true
    }

    // A PAM module that never answers (a server that is gone) must not leave the pill
    // rippling with the keyboard dead.
    Timer {
        interval: 120000
        running: root.checking
        onTriggered: {
            pam.abort()
            root.reject()
        }
    }

    // ---- Lockout notice. The login stack runs pam_faillock: after `deny` wrong
    // passwords the account is refused for `unlockTime` seconds, right password
    // or not. Read its settings and tally to say so and count down.

    property int deny: 3
    property int unlockTime: 600
    property int failInterval: 900
    property double lockedUntil: 0      // ms since epoch
    property int lockoutLeft: 0         // seconds; 0 when not locked out

    function setting(conf, name, fallback) {
        const found = conf.match(new RegExp("^\\s*" + name + "\\s*=\\s*(\\d+)", "m"))
        return found ? parseInt(found[1]) : fallback
    }
    function readTally(listing) {
        // Lines look like "2026-11-12 22:35:34 SVC login V"; V marks a failure that still counts.
        const times = listing.split("\n")
            .map(line => line.match(/^(\d{4}-\d\d-\d\d) (\d\d:\d\d:\d\d)\s.*\sV\s*$/))
            .filter(found => found)
            .map(found => new Date(found[1] + "T" + found[2]).getTime())
        const latest = Math.max(0, ...times)
        const counted = times.filter(t => latest - t < failInterval * 1000).length
        lockedUntil = counted >= deny ? latest + unlockTime * 1000 : 0
        tick()
    }
    function tick() {
        lockoutLeft = Math.max(0, Math.ceil((lockedUntil - Date.now()) / 1000))
    }

    FileView {
        path: "/etc/security/faillock.conf"
        printErrors: false
        onLoaded: {
            root.deny = root.setting(text(), "deny", 3)
            root.unlockTime = root.setting(text(), "unlock_time", 600)
            root.failInterval = root.setting(text(), "fail_interval", 900)
            tallyQuery.running = true
        }
    }
    Process {
        id: tallyQuery
        running: true
        command: ["faillock", "--user", Quickshell.env("USER")]
        stdout: StdioCollector { onStreamFinished: root.readTally(text) }
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.lockoutLeft > 0
        onTriggered: root.tick()
    }

    PamContext {
        id: pam
        // /etc/pam.d/login, the same stack hyprlock used
        config: "login"

        onPamMessage: {
            if (responseRequired) respond(root.text)
        }
        onCompleted: result => {
            if (result === PamResult.Success) {
                root.checking = false
                root.text = ""
                root.leaving = true
            } else {
                root.reject()
            }
        }
        onError: root.reject()
    }

    // ---- Media: the bar's media island state (MediaState.qml): MPRIS players
    // first, mpd through mpc, with covers, seeking and the play/pause fade.

    MediaState { id: mediaState }

    readonly property bool mediaActive: mediaState.active
    readonly property bool mediaPlaying: mediaState.playing
    readonly property string mediaTitle: mediaState.title
    readonly property string mediaArtist: mediaState.artist
    readonly property string mediaArt: mediaState.art
    readonly property real mediaProgress: mediaState.progress
    readonly property real mediaPosition: mediaState.position
    readonly property real mediaLength: mediaState.length
    readonly property bool mediaCanSeek: mediaState.canSeek
    readonly property bool mediaStopping: mediaState.stopping

    function mediaToggle() { mediaState.toggle() }
    function mediaNext() { mediaState.next() }
    function mediaPrev() { mediaState.prev() }
    function mediaSeekTo(fraction) { mediaState.seekTo(fraction) }
    function mediaClock(seconds) { return mediaState.clock(seconds) }

    // Desktop audio for the equalizer, from cava, only while something plays.
    property var audioLevels: []
    Process {
        running: root.mediaPlaying
        command: ["cava", "-p", Quickshell.shellPath("cava.conf")]
        stdout: SplitParser {
            onRead: data => root.audioLevels = data.split(";").slice(0, 10).map(v => parseInt(v) / 100 || 0)
        }
        onRunningChanged: if (!running) root.audioLevels = []
    }

    // ---- Everything in the bar's notification history. The bar owns it, so ask it.

    readonly property string shellPath: Quickshell.shellPath("shell.qml")
    property ListModel cards: ListModel {}
    property string lastList: ""
    property var dismissed: ({})     // nids dismissed here that the bar may still list

    function showNotifications(json) {
        if (json === lastList) return
        var fresh
        try {
            fresh = JSON.parse(json).filter(n => !dismissed[n.nid])
        } catch (e) {
            return      // bar not running (yet)
        }
        lastList = json
        // Change the model in place so cards that stay do not animate again.
        for (var i = cards.count - 1; i >= 0; i--) {
            if (!fresh.some(n => n.nid === cards.get(i).nid)) cards.remove(i)
        }
        for (i = 0; i < fresh.length; i++) {
            if (i < cards.count && cards.get(i).nid === fresh[i].nid) cards.set(i, fresh[i])
            else cards.insert(i, fresh[i])
        }
        while (cards.count > fresh.length) cards.remove(cards.count - 1)
    }

    // Gone from the lock and from the bar's history.
    function dismiss(nid) {
        dismissed[nid] = true
        for (var i = 0; i < cards.count; i++) {
            if (cards.get(i).nid === nid) {
                cards.remove(i)
                break
            }
        }
        Quickshell.execDetached(["qs", "-p", shellPath, "ipc", "call", "notifications", "dismiss", String(nid)])
    }

    Process {
        id: listQuery
        command: ["qs", "-p", root.shellPath, "ipc", "call", "notifications", "list"]
        stdout: StdioCollector { onStreamFinished: root.showNotifications(text.trim()) }
    }
    Timer {
        interval: 2000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: listQuery.running = true
    }
}
