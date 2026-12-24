import QtQuick
import Quickshell
import Quickshell.Io

// Brightness of the laptop panel and any monitor that listens (brightness.py).
// `level` answers at once; the screens follow as fast as they can.
QtObject {
    id: state

    property bool active: true
    property int displays: 0
    property bool blocked: false        // there are monitors, but no permission to talk to them
    property int level: 0               // percent
    readonly property bool available: active && displays > 0

    // Changed by a key the firmware handles itself
    signal keyPressed()

    function set(percent) {
        if (!available) return
        level = Math.max(0, Math.min(100, Math.round(percent)))
        settling.restart()
        helper.write("set " + level + "\n")
    }
    function nudge(steps) { set(level + steps * ShellConfig.volumeStep) }
    // Monitors have buttons of their own, and don't tell.
    function refresh() {
        if (!available || settling.running || fresh.running) return
        fresh.restart()
        helper.write("refresh\n")
    }

    onActiveChanged: if (!active) displays = 0

    property Timer settling: Timer { interval: 1500 }
    property Timer fresh: Timer { interval: 5000 }
    property Timer again: Timer {
        interval: 5000
        onTriggered: state.helper.running = Qt.binding(() => state.active)
    }
    property Process helper: Process {
        running: state.active
        stdinEnabled: true
        command: ["python3", "-I", "-S", Quickshell.shellPath("brightness.py")]
        stdout: SplitParser {
            onRead: data => {
                var m
                try { m = JSON.parse(data) } catch (e) { return }
                if (m.displays !== undefined) {
                    state.blocked = m.blocked
                    state.displays = state.active ? m.displays : 0
                    if (!state.settling.running) state.level = m.level
                } else if (m.key || !state.settling.running) {
                    state.level = m.level
                    if (m.key) state.keyPressed()
                }
            }
        }
        onExited: if (state.active) state.again.start()
    }
}
