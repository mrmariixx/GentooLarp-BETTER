pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The shell's own options. Only what differs from `defaults` is kept, in
// config.json next to shell.qml; the Settings window's Shell page edits it and
// a change applies at once. Everything here also works with no file at all.
QtObject {
    id: config

    readonly property var defaults: ({
        monitor: "",            // output the bar sits on, e.g. "DP-1"; empty lets Hyprland pick
        workspaces: 9,          // lights in the middle of the bar
        clock24h: true,
        stats: true,            // RAM, CPU and temperature pills: all of them,
        statMemory: true,       // or one by one
        statCpu: true,
        statTemp: true,
        brightness: true,       // sun on the bar, when a screen can be controlled
        battery: true,          // battery level, on a laptop
        tooltips: true,         // a word about whatever on the bar is under the pointer
        wallpaper: "",          // who draws it: "shell", "yin", "off" for something else; empty finds out
        wallpaperEffect: "wipe",    // how a new one appears, see WallpaperFade.qml
        volumeStep: 5,          // percent per scroll step, volume and brightness
        terminal: "",           // for terminal apps in the launcher; empty finds one
        browser: "",            // what the browser and files shortcuts open (scripts/open)
        files: "",
        lockAfter: 0,           // minutes without input until the screen locks; 0 never
        screenOffAfter: 0,      // the same for turning the screens off
        screenshotDir: "",      // empty: Screenshots in your pictures folder
        logo: "",               // picture for the bar's logo; empty follows the distro
        trayCompanions: {}      // tray ids folded into another app's menu: { "app id": "helper id" }
    })
    property var saved: ({})
    property var trial: ({})        // shown without being saved, while the setup wizard is open

    readonly property string monitor: String(value("monitor"))
    readonly property int workspaces: Math.max(1, Math.min(10, parseInt(value("workspaces")) || defaults.workspaces))
    readonly property bool clock24h: value("clock24h") !== false
    readonly property bool stats: value("stats") !== false
    readonly property bool statMemory: stats && value("statMemory") !== false
    readonly property bool statCpu: stats && value("statCpu") !== false
    readonly property bool statTemp: stats && value("statTemp") !== false
    readonly property bool brightness: value("brightness") !== false
    readonly property bool battery: value("battery") !== false
    readonly property bool tooltips: value("tooltips") !== false
    readonly property string wallpaper: String(value("wallpaper"))
    readonly property int volumeStep: Math.max(1, Math.min(20, parseInt(value("volumeStep")) || defaults.volumeStep))
    readonly property string terminal: String(value("terminal"))
    readonly property int lockAfter: Math.max(0, parseInt(value("lockAfter")) || 0)
    readonly property int screenOffAfter: Math.max(0, parseInt(value("screenOffAfter")) || 0)
    readonly property string screenshotDir: String(value("screenshotDir")).replace(/^~(?=\/|$)/, Quickshell.env("HOME"))
    readonly property string logo: String(value("logo")).replace(/^~(?=\/|$)/, Quickshell.env("HOME"))
    readonly property var trayCompanions: value("trayCompanions")

    // Terminal apps: the terminal from the settings, else $TERMINAL, else the first one
    // installed. All of these take a command after -e, bar the two that take it bare.
    readonly property string terminalScript: 'want=$1; shift; for t in "$want" "$TERMINAL" foot kitty ghostty alacritty wezterm konsole gnome-terminal xterm; do '
        + 'command -v "$t" >/dev/null 2>&1 || continue; case ${t##*/} in gnome-terminal) exec "$t" -- "$@";; wezterm) exec "$t" start -- "$@";; '
        + '*) exec "$t" -e "$@";; esac; done; notify-send "Terminal" "No terminal found. Set one in Settings, under Shell."'

    function value(key) { return trial[key] ?? saved[key] ?? defaults[key] }
    function changed(key) { return saved[key] !== undefined }
    function set(key, v) {
        const next = Object.assign({}, saved)
        if (v === defaults[key]) delete next[key]
        else next[key] = v
        saved = next
        file.setText(JSON.stringify(next, null, 2) + "\n")
    }
    function reset(key) { set(key, defaults[key]) }

    property FileView file: FileView {
        path: Quickshell.shellPath("config.json")
        blockLoading: true
        atomicWrites: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const data = JSON.parse(text() || "{}")
                if (data && typeof data === "object" && !Array.isArray(data)) config.saved = data
            } catch (e) {
                console.warn("config.json:", e.message)     // keep the last good values
            }
        }
    }
}
