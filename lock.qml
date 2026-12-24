//@ pragma Env QSG_RENDER_LOOP=threaded

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

// The lock screen. Runs as its own process (start it through scripts/lock):
// locks at once and quits after a successful unlock. If it dies any other way
// Hyprland keeps the session locked and the wrapper starts it again.
ShellRoot {
    // Editing files while locked must not reload the lock.
    Component.onCompleted: Quickshell.watchFiles = false

    // For trying the lock out: LOCK_TEST_UNLOCK_AFTER=20 unlocks by itself after 20s.
    readonly property int testUnlockAfter: parseInt(Quickshell.env("LOCK_TEST_UNLOCK_AFTER") ?? "") || 0

    LockContext {
        id: lockContext
        onLeavingChanged: if (leaving) exit.start()
    }

    WlSessionLock {
        id: lock
        locked: true
        // Also signalled when the compositor turns the lock down (another locker holds it).
        // Staying around then would lock nothing and make scripts/lock think it is locked.
        onSecureChanged: if (!secure && !lockContext.leaving) Qt.exit(1)

        WlSessionLockSurface {
            color: "transparent"

            LockSurface {
                anchors.fill: parent
                context: lockContext
            }
        }
    }

    // The compositor answers within 5s, or says nothing when it can't take the lock.
    Timer { interval: 1000; running: true; onTriggered: if (!lock.locked && !lockContext.leaving) Qt.exit(1) }
    Timer { interval: 10000; running: true; onTriggered: if (!lock.secure && !lockContext.leaving) Qt.exit(1) }

    // Let the pill fly back to the bar, then release the session and quit.
    Timer {
        id: exit
        interval: 450
        onTriggered: {
            lock.locked = false
            quit.start()
        }
    }
    Timer { id: quit; interval: 150; onTriggered: answered.running = true }
    // Not before Hyprland has answered something: when it is busy and this is gone before it
    // gets to the unlock, it throws that away and the session stays locked.
    Process {
        id: answered
        command: ["sh", "-c", "for i in 1 2 3 4 5 6; do case $(hyprctl locked 2>/dev/null) in true|false) exit ;; esac; sleep 0.2; done"]
        onExited: Qt.quit()
    }

    Timer {
        interval: testUnlockAfter * 1000
        running: testUnlockAfter > 0
        onTriggered: lockContext.leaving = true
    }
}
