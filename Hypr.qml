pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Hyprland dispatches in the dialect of the running compositor: with a Lua config
// (the only kind since 0.57) it takes hl.dsp.* expressions, with a hyprland.conf
// the classic "workspace 3" words.
QtObject {
    id: hypr

    // The file is the guess until Hyprland has answered; versions without `status` are classic.
    property bool lua: luaConfig.loaded
    // tries both dialects: right after a start `lua` may not have its answer yet
    readonly property var logoutCommand: ["sh", "-c", 'command -v hyprshutdown >/dev/null 2>&1 && exec hyprshutdown; hyprctl dispatch "hl.dsp.exit()" | grep -q "^ok" || exec hyprctl dispatch exit']

    function screens(on) {
        Hyprland.dispatch(lua ? 'hl.dsp.dpms({ action = "' + (on ? "on" : "off") + '" })' : "dpms " + (on ? "on" : "off"))
    }
    function focusWorkspace(id) {
        Hyprland.dispatch(lua ? "hl.dsp.focus({ workspace = " + id + " })" : "workspace " + id)
    }

    property FileView luaConfig: FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/hypr/hyprland.lua"
        blockLoading: true
        printErrors: false
    }
    property Process query: Process {
        running: true
        command: ["hyprctl", "status"]
        stdout: StdioCollector { onStreamFinished: hypr.lua = /configProvider:\s*lua/.test(text) }
    }
}
