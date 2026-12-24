//@ pragma Env QSG_RENDER_LOOP=threaded

import Quickshell

// The password prompt as a process of its own (qs -p ~/.config/quickshell/polkit.qml), for a desktop
// that doesn't run the bar. The bar brings the same one along when GENTOOLARP_POLKIT=1 is set, which
// is how hypr/gentoolarp-shell.lua starts it.
ShellRoot {
    // Editing files must not re-register the agent mid-request.
    Component.onCompleted: Quickshell.watchFiles = false
    PolkitPrompt {}
}
