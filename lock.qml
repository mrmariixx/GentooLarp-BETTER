//@ pragma Env QSG_RENDER_LOOP=threaded

import Quickshell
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

        WlSessionLockSurface {
            color: "transparent"

            LockSurface {
                anchors.fill: parent
                context: lockContext
            }
        }
    }

    // Let the pill fly back to the bar, then release the session and quit.
    Timer {
        id: exit
        interval: 450
        onTriggered: {
            lock.locked = false
            quit.start()
        }
    }
    Timer { id: quit; interval: 150; onTriggered: Qt.quit() }

    Timer {
        interval: testUnlockAfter * 1000
        running: testUnlockAfter > 0
        onTriggered: lockContext.leaving = true
    }
}
