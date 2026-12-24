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

    // the same as hypr/gamemode.lua, in the words a hyprland.conf uses
    readonly property var gameModeCommand: lua
        ? ["hyprctl", "eval", `dofile(${JSON.stringify(Quickshell.shellPath("hypr/gamemode.lua"))})`]
        : ["hyprctl", "--batch", ["animations:enabled 0", "decoration:rounding 0", "decoration:active_opacity 1", "decoration:inactive_opacity 1",
            "decoration:blur:enabled 0", "decoration:shadow:enabled 0", "general:gaps_in 0", "general:gaps_out 0",
            "misc:disable_hyprland_logo 1", "misc:disable_splash_rendering 1", "misc:background_color rgb(000000)"].map(k => "keyword " + k).join(" ; ")]

    // looks switched off for good, but not game mode's whole list
    function effectsCommand(blur, animations) {
        const off = [["decoration", "blur", blur], ["animations", "", animations]].filter(e => !e[2])
        return lua
            ? ["hyprctl", "eval", "hl.config({ " + off.map(e => e[1] ? `${e[0]} = { ${e[1]} = { enabled = false } }` : `${e[0]} = { enabled = false }`).join(", ") + " })"]
            : ["hyprctl", "--batch", off.map(e => `keyword ${e[0]}:${e[1] ? e[1] + ":" : ""}enabled 0`).join(" ; ")]
    }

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
