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
        language: "",           // "it", "de"...: one from Lang.qml; empty follows the system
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
        lite: false,            // least work: a still bar, no audio wave on it, the clock's colon doesn't blink
        liveWallpaper: true,    // off: a live one stands still, as a picture, and its player is gone
        blur: true,             // off: Hyprland's blur stays off, whatever its config says
        animations: true,       // and its animations
        wallpaper: "",          // who draws it: "shell", "yin", "off" for something else; empty finds out
        wallpaperEffect: "wipe",    // how a new one appears, see WallpaperFade.qml
        wallpaperDir: "",       // where Super+W looks; empty: Wallpapers in your pictures folder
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
    property string unreadable: ""  // the file's text when it isn't valid; kept as config.json.broken before a change replaces it
    property var trial: ({})        // shown without being saved, while the setup wizard is open

    readonly property string language: String(value("language"))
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
    readonly property bool lite: value("lite") === true
    readonly property bool liveWallpaper: value("liveWallpaper") !== false
    readonly property bool blur: value("blur") !== false
    readonly property bool animations: value("animations") !== false
    readonly property string wallpaper: String(value("wallpaper"))
    readonly property int volumeStep: Math.max(1, Math.min(20, parseInt(value("volumeStep")) || defaults.volumeStep))
    readonly property string terminal: String(value("terminal"))
    readonly property int lockAfter: Math.max(0, Math.min(10080, parseInt(value("lockAfter")) || 0))
    readonly property int screenOffAfter: Math.max(0, Math.min(10080, parseInt(value("screenOffAfter")) || 0))
    readonly property string screenshotDir: String(value("screenshotDir")).replace(/^~(?=\/|$)/, Quickshell.env("HOME"))
    readonly property string logo: String(value("logo")).replace(/^~(?=\/|$)/, Quickshell.env("HOME"))
    readonly property var trayCompanions: value("trayCompanions")

    // For whatever isn't part of the shell: without the allocator setting hypr/gentoolarp-shell.lua gives the bar
    readonly property var appEnv: Quickshell.env("MALLOC_CONF") === "narenas:2,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0" ? ({ MALLOC_CONF: null }) : ({})

    // Terminal apps: the terminal from the settings, else $TERMINAL, else the first one
    // installed. All of these take a command after -e, bar the two that take it bare.
    readonly property string terminalScript: 'want=$1; shift; for t in "$want" "$TERMINAL" foot kitty ghostty alacritty wezterm konsole gnome-terminal xterm; do '
        + 'command -v "$t" >/dev/null 2>&1 || continue; case ${t##*/} in gnome-terminal) exec "$t" -- "$@";; wezterm) exec "$t" start -- "$@";; '
        + '*) exec "$t" -e "$@";; esac; done; notify-send "Terminal" "No terminal found. Set one in Settings, under Shell."'

    function value(key) { return usable(key, trial[key]) ?? usable(key, saved[key]) ?? defaults[key] }
    // a value of the wrong kind, from editing the file by hand, counts as not set
    function usable(key, v) {
        const d = defaults[key]
        if (d === undefined || v === undefined || v === null) return v
        if (typeof d === "number" && typeof v === "string") { const n = parseFloat(v); return isNaN(n) ? undefined : n }
        if (typeof d === "string" && typeof v === "number") return String(v)
        return typeof v === typeof d && !Array.isArray(v) ? v : undefined
    }
    function changed(key) { return saved[key] !== undefined }
    function set(key, v) {
        const next = Object.assign({}, saved)
        if (v === defaults[key]) delete next[key]
        else next[key] = v
        saved = next
        if (unreadable) Quickshell.execDetached(["sh", "-c", 'printf %s "$1" > "$2"', "sh", unreadable, file.path + ".broken"])
        unreadable = ""
        file.setText(JSON.stringify(next, null, 2) + "\n")
    }
    function reset(key) { set(key, defaults[key]) }

    // at once: until the file says it is loaded, whoever starts would act on the defaults
    Component.onCompleted: read()
    function read() {
        const text = file.text()
        try {
            const data = JSON.parse(text || "{}")
            if (!data || typeof data !== "object" || Array.isArray(data)) throw new Error("not a list of settings")
            saved = data
            unreadable = ""
        } catch (e) {
            console.warn("config.json:", e.message)     // keep the last good values
            unreadable = text
        }
    }
    property FileView file: FileView {
        path: Quickshell.shellPath("config.json")
        blockLoading: true
        atomicWrites: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: config.read()
    }
}
