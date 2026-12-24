//@ pragma Env QSG_RENDER_LOOP=threaded
//@ pragma Env QT_IM_MODULE=none

import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Effects
import "SettingsFile.js" as Format

// Shell Settings: a small Hyprland settings window, opened from the distro logo's
// dropdown (SystemMenu.qml) or with:  qs -p ~/.config/quickshell/settings.qml
//
// Changes apply live (hyprctl eval for a Lua config, hyprctl keyword for a
// hyprland.conf) and are written to ~/.config/hypr/shell-settings.{json,lua,conf}.
// The main Hyprland config loads that file at its very end, so anything set here
// wins over the hand-written config and the user's own file is never rewritten
// (the "Make permanent" banner only appends the one include line).
ShellRoot {
    id: app

    // ---- files ------------------------------------------------------------------------
    readonly property string home: Quickshell.env("HOME")
    readonly property string hyprDir: (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/hypr"
    readonly property bool lua: luaConf.loaded
    readonly property string mainConfig: hyprDir + (lua ? "/hyprland.lua" : "/hyprland.conf")
    readonly property string dataFile: hyprDir + "/shell-settings.json"
    readonly property string outFile: hyprDir + (lua ? "/shell-settings.lua" : "/shell-settings.conf")
    readonly property string windowTitle: Lang.t("Shell Settings")

    FileView {
        id: luaConf
        path: app.hyprDir + "/hyprland.lua"
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: app.luaText = text() ?? ""
    }
    FileView {
        id: confConf
        path: app.hyprDir + "/hyprland.conf"
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
    }
    // Does the main config load our file? If not, changes only last until Hyprland restarts.
    readonly property bool includedEnd: {
        const t = (lua ? luaText : confConf.text()) ?? ""
        return /^(?!\s*(--|#)).*shell-settings\.(lua|conf)/m.test(t)
    }
    // Lua configs also load a preamble first, which records binds for the Keybinds page
    readonly property bool includedPre: !lua || /^(?!\s*--).*shell-settings-pre\.lua/m.test(luaText)
    readonly property bool included: includedEnd && includedPre
    readonly property string preSource: Quickshell.shellPath("hypr/shell-settings-pre.lua")
    readonly property string preFile: hyprDir + "/shell-settings-pre.lua"

    FileView {
        id: dataView
        path: app.dataFile
        blockLoading: true
        atomicWrites: true
        watchChanges: true
        printErrors: false
        // written by the setup wizard meanwhile: go on from that, not from what was here before
        onFileChanged: if (!saveTimer.running) reload()
        onLoaded: if (app.written !== "" && text() !== app.written && !saveTimer.running) { app.takeSaved(text()); outsideRead.restart() }
    }
    FileView {
        id: outView
        path: app.outFile
        atomicWrites: true
        printErrors: false
        // writes are async: reload only once the new file is on disk, or Hyprland re-reads the old values
        onSaved: if (app.reloadAfterSave) { app.reloadAfterSave = false; reloader.running = true }
        onSaveFailed: (err) => { app.reloadAfterSave = false; app.flash(Lang.t("Couldn't save ") + app.outFile + ": " + err, true) }
    }
    Connections {
        target: ShellConfig.file
        function onSaveFailed(err) { app.flash(Lang.t("Couldn't save ") + ShellConfig.file.path + ": " + err, true) }
    }

    // ---- the settings -------------------------------------------------------------------
    // key = Hyprland option path with dots (getoption uses colons).
    readonly property var pages: [
        { id: "shell", label: Lang.t("Shell"), icon: 0xF08C6, items: [
            { action: "setup", label: Lang.t("Setup wizard"), button: Lang.t("Open") },
            { action: "firstboot", label: Lang.t("First boot"), desc: Lang.t("Super+Shift+Esc ends it"), button: Lang.t("Try"), firstBoot: true },
            { key: "shell.language", label: Lang.t("Language"), type: "choice", options: [["", Lang.t("Automatic")]].concat(Lang.all) },
            { head: Lang.t("Bar") },
            { key: "shell.monitor", label: Lang.t("Monitor"), type: "choice", monitorNames: true },
            { key: "shell.workspaces", label: Lang.t("Workspaces"), type: "int", min: 1, max: 10 },
            { key: "shell.clock24h", label: Lang.t("24-hour clock"), type: "bool" },
            { key: "shell.stats", label: Lang.t("System readings"), type: "bool" },
            { key: "shell.statMemory", label: Lang.t("Memory"), type: "bool", needs: "shell.stats" },
            { key: "shell.statCpu", label: "CPU", type: "bool", needs: "shell.stats" },
            { key: "shell.statTemp", label: Lang.t("Temperature"), type: "bool", needs: "shell.stats" },
            { key: "shell.brightness", label: Lang.t("Brightness"), type: "bool" },
            { key: "shell.battery", label: Lang.t("Battery"), type: "bool" },
            { key: "shell.tooltips", label: Lang.t("Descriptions on hover"), type: "bool" },
            { key: "shell.volumeStep", label: Lang.t("Scroll step"), type: "int", min: 1, max: 20, unit: "%" },
            { head: Lang.t("Left alone") },
            { key: "shell.lockAfter", label: Lang.t("Lock after"), desc: Lang.t("0 never locks"), type: "int", min: 0, max: 60, unit: "min" },
            { key: "shell.screenOffAfter", label: Lang.t("Screens off after"), desc: Lang.t("0 keeps them on"), type: "int", min: 0, max: 60, unit: "min" },
            { head: Lang.t("Apps & files") },
            { key: "shell.terminal", label: Lang.t("Terminal"), desc: Lang.t("e.g. kitty"), type: "text" },
            { key: "shell.browser", label: Lang.t("Browser"), type: "text" },
            { key: "shell.files", label: Lang.t("File manager"), type: "text" },
            { key: "shell.screenshotDir", label: Lang.t("Screenshots folder"), type: "text" },
            { key: "shell.logo", label: Lang.t("Logo"), type: "text" },
            { head: Lang.t("Saved in") },
            { about: true }
        ] },
        { id: "themes", label: Lang.t("Themes"), icon: 0xF03D8, items: [
            { studio: true },
            { head: Lang.t("Wallpaper") },
            { key: "shell.wallpaper", label: Lang.t("Shown by"), type: "choice", internal: true,
              options: [["", Lang.t("Automatic")], ["shell", Lang.t("Built-in")], ["yin", "yin"], ["off", Lang.t("Something else")]] },
            { yin: true, internal: true },
            { key: "shell.wallpaperEffect", label: Lang.t("Transition"), type: "choice",
              options: [["wipe", Lang.t("Wipe")], ["circle", Lang.t("Circle")], ["ripple", Lang.t("Ripple")], ["burn", Lang.t("Burn")], ["pixel", Lang.t("Pixel")], ["paint", Lang.t("Paint")], ["random", Lang.t("Random")], ["none", Lang.t("None")]] }
        ] },
        { id: "look", label: Lang.t("Appearance"), icon: 0xF0335, items: [
            { head: Lang.t("Windows") },
            { key: "general.gaps_in", label: Lang.t("Inner gaps"), type: "int", min: 0, max: 40, unit: "px" },
            { key: "general.gaps_out", label: Lang.t("Outer gaps"), type: "int", min: 0, max: 80, unit: "px" },
            { key: "general.border_size", label: Lang.t("Border width"), type: "int", min: 0, max: 10, unit: "px" },
            { key: "decoration.rounding", label: Lang.t("Corner radius"), type: "int", min: 0, max: 40, unit: "px" },
            { key: "decoration.rounding_power", label: Lang.t("Corner shape"), desc: Lang.t("2 is round, higher is squarer"), type: "float", min: 1, max: 10, step: 0.1 },
            { head: Lang.t("Transparency") },
            { key: "decoration.active_opacity", label: Lang.t("Focused window"), type: "float", min: 0.3, max: 1, step: 0.01, percent: true },
            { key: "decoration.inactive_opacity", label: Lang.t("Other windows"), type: "float", min: 0.3, max: 1, step: 0.01, percent: true },
            { key: "decoration.dim_inactive", label: Lang.t("Dim unfocused windows"), type: "bool" },
            { head: Lang.t("Blur") },
            { key: "decoration.blur.enabled", label: Lang.t("Blur behind windows"), type: "bool" },
            { key: "decoration.blur.size", label: Lang.t("Blur size"), type: "int", min: 1, max: 20, needs: "decoration.blur.enabled" },
            { key: "decoration.blur.passes", label: Lang.t("Blur passes"), type: "int", min: 1, max: 6, needs: "decoration.blur.enabled" },
            { key: "decoration.blur.vibrancy", label: Lang.t("Vibrancy"), type: "float", min: 0, max: 1, step: 0.01, percent: true, needs: "decoration.blur.enabled" },
            { head: Lang.t("Shadows & motion") },
            { key: "decoration.shadow.enabled", label: Lang.t("Window shadows"), type: "bool" },
            { key: "decoration.shadow.range", label: Lang.t("Shadow size"), type: "int", min: 0, max: 60, unit: "px", needs: "decoration.shadow.enabled" },
            { key: "animations.enabled", label: Lang.t("Animations"), type: "bool" }
        ] },
        { id: "windows", label: Lang.t("Windows"), icon: 0xF056E, items: [
            { head: Lang.t("Tiling") },
            { key: "general.layout", label: Lang.t("Layout"), type: "choice",
              options: [["dwindle", "Dwindle"], ["master", "Master"], ["scrolling", Lang.t("Scrolling")]] },
            { key: "dwindle.preserve_split", label: Lang.t("Keep split direction"), type: "bool" },
            { key: "general.resize_on_border", label: Lang.t("Resize by dragging borders"), type: "bool" },
            { head: Lang.t("Focus") },
            { key: "input.follow_mouse", label: Lang.t("Focus follows mouse"), type: "choice",
              options: [[0, Lang.t("Off")], [1, Lang.t("Always")], [2, Lang.t("On click")], [3, Lang.t("Separate")]] },
            { key: "misc.focus_on_activate", label: Lang.t("Focus apps that ask for it"), type: "bool" }
        ] },
        { id: "input", label: Lang.t("Keyboard & mouse"), icon: 0xF037D, items: [
            { head: Lang.t("Keyboard") },
            { key: "input.kb_layout", label: Lang.t("Keyboard layout"), desc: Lang.t("e.g. us,de"), type: "text" },
            { key: "input.kb_variant", label: Lang.t("Variant"), desc: Lang.t("e.g. dvorak"), type: "text" },
            { key: "input.kb_options", label: Lang.t("XKB options"), desc: Lang.t("e.g. caps:escape"), type: "text" },
            { key: "input.repeat_rate", label: Lang.t("Repeat rate"), type: "int", min: 5, max: 80, unit: "/s" },
            { key: "input.repeat_delay", label: Lang.t("Repeat delay"), type: "int", min: 150, max: 1000, step: 10, unit: "ms" },
            { key: "input.numlock_by_default", label: Lang.t("Num Lock on at login"), type: "bool" },
            { head: Lang.t("Shortcuts") },
            { action: "keybinds", label: Lang.t("Keyboard shortcuts"), button: Lang.t("Open") },
            { head: Lang.t("Mouse") },
            { key: "input.sensitivity", label: Lang.t("Pointer speed"), type: "float", min: -1, max: 1, step: 0.05 },
            { key: "input.accel_profile", label: Lang.t("Acceleration"), type: "choice",
              options: [["", Lang.t("Default")], ["flat", Lang.t("Flat")], ["adaptive", Lang.t("Adaptive")]] },
            { key: "input.natural_scroll", label: Lang.t("Natural scrolling"), type: "bool" },
            { head: Lang.t("Touchpad") },
            { key: "input.touchpad.natural_scroll", label: Lang.t("Natural scrolling"), type: "bool" },
            { key: "input.touchpad.tap-to-click", label: Lang.t("Tap to click"), type: "bool" },
            { key: "input.touchpad.disable_while_typing", label: Lang.t("Disable while typing"), type: "bool" }
        ] },
        { id: "keys", parent: "input", label: Lang.t("Keybinds"), icon: 0xF030C, items: [
            { keybinds: true }
        ] },
        { id: "display", label: Lang.t("Display"), icon: 0xF0379, items: [
            { head: Lang.t("Screens") },
            { monitors: true },
            { key: "misc.vrr", label: Lang.t("Variable refresh rate"), desc: "G-Sync / FreeSync", type: "choice",
              options: [[0, Lang.t("Off")], [1, Lang.t("Always")], [2, Lang.t("Fullscreen")]] },
            { head: Lang.t("Cursor") },
            { key: "cursor.inactive_timeout", label: Lang.t("Hide idle cursor"), desc: Lang.t("0 never hides it"), type: "int", min: 0, max: 30, unit: "s" },
            { key: "cursor.hide_on_key_press", label: Lang.t("Hide cursor while typing"), type: "bool" }
        ] },
        { id: "admin", label: Lang.t("Admin"), icon: 0xF05B7, items: [
            { head: Lang.t("Updates") },
            { admin: "version" },
            { head: Lang.t("Bar") },
            { admin: "bar" },
            { admin: "health" },
            { admin: "log" },
            { head: Lang.t("Backups") },
            { admin: "backups" },
            { head: Lang.t("Release"), maintainer: true },
            { admin: "export", maintainer: true }
        ] }
    ]

    readonly property var allKeys: {
        const out = []
        for (const p of pages) for (const it of p.items) if (it.key && !shellKey(it.key)) out.push(it.key)
        return out
    }
    function itemFor(key) {
        for (const p of pages) for (const it of p.items) if (it.key === key) return it
        return null
    }

    // values = what Hyprland reports now; overrides = what this window saved
    property var values: ({})
    property var overrides: ({})
    // the value each setting had before this window first changed it (your config's)
    property var bases: ({})
    property bool loaded: false
    property string page: "shell"
    readonly property var current: pages.find(p => p.id === page) ?? pages[0]
    // sub-pages (Keybinds) aren't in the sidebar; their parent stays highlighted
    readonly property var navPages: pages.filter(p => !p.parent)
    readonly property string navPage: current.parent ?? page
    property string status: ""
    property bool statusError: false

    // "shell.*" are the shell's own options (ShellConfig, config.json); the rest is Hyprland's.
    function shellKey(key) { return key.startsWith("shell.") ? key.slice(6) : "" }
    function get(key) { return shellKey(key) ? ShellConfig.value(shellKey(key)) : values[key] }
    function isOverridden(key) { return shellKey(key) ? ShellConfig.changed(shellKey(key)) : overrides.hasOwnProperty(key) }

    function same(a, b) {
        if (typeof a === "number" && typeof b === "number") return Math.abs(a - b) < 1e-6
        return a === b
    }
    function set(key, v) {
        if (shellKey(key)) {
            ShellConfig.set(shellKey(key), typeof v === "string" ? v.trim() : v)
            return
        }
        if (same(values[key], v)) return
        if (!prior.hasOwnProperty(key)) prior[key] = [overrides[key], bases[key]]
        if (!isOverridden(key) && !bases.hasOwnProperty(key) && values[key] !== undefined) {
            const nb = Object.assign({}, bases); nb[key] = values[key]; bases = nb
        }
        const nv = Object.assign({}, values); nv[key] = v; values = nv
        const no = Object.assign({}, overrides)
        if (bases.hasOwnProperty(key) && same(bases[key], v)) {
            // back to the original: not a change any more
            delete no[key]
            const nb = Object.assign({}, bases); delete nb[key]; bases = nb
        } else {
            no[key] = v
        }
        overrides = no
        pending[key] = v
        applyTimer.restart()
        saveTimer.restart()
    }
    function reset(key) {
        if (shellKey(key)) {
            ShellConfig.reset(shellKey(key))
            return
        }
        if (!isOverridden(key)) return
        const no = Object.assign({}, overrides); delete no[key]; overrides = no
        const nb = Object.assign({}, bases); delete nb[key]; bases = nb
        delete pending[key]
        reloadAfterSave = true
        saveTimer.restart()
    }
    function resetAll() {
        if (Object.keys(overrides).length === 0 && !keyEditCount) return
        overrides = ({})
        bases = ({})
        keyMoves = ({})
        keyDisabled = []
        keyCustom = []
        pending = ({})
        reloadAfterSave = true
        saveTimer.restart()
    }
    function flash(text, isError) {
        status = text
        statusError = !!isError
        statusTimer.restart()
    }
    Timer { id: statusTimer; interval: 4500; onTriggered: app.status = "" }

    // ---- keybinds ------------------------------------------------------------------------
    // binds = what the preamble recorded in Hyprland (shell_dump); the edits made here are
    // keyed by a bind's ORIGINAL keys, normalised like the preamble's shell_norm().
    property var binds: []
    property bool bindsAvailable: false
    property bool bindsLoaded: false
    property var keyMoves: ({})        // { "SUPER + D": "SUPER + A" }
    property var keyDisabled: []       // [ "F4" ]
    property var keyCustom: []         // [ { keys, command, label } ]
    property string bindFilter: ""
    readonly property string bindsDump: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/shell-settings-binds.json"
    // filled when hyprland.lua (re)loads; bindings straight on text() looped
    property string luaText: ""
    readonly property var configLines: luaText.split("\n")

    function normKeys(keys) { return Format.normKeys(keys) }
    function sameKeys(a, b) { return normKeys(a).toLowerCase() === normKeys(b).toLowerCase() }

    function prettyKeys(keys) { return Lang.keys(Format.prettyKeys(keys)) }

    // What a bind does, from the config itself: its description, else the comment above
    // the hl.bind call (skipping loop headers), else the dispatcher.
    function bindSource(b) {
        if (b.custom || !/hyprland\.lua$/.test(b.src) || b.line <= 0) return null
        const L = configLines
        let start = b.line - 1
        for (let k = start; k >= Math.max(0, start - 8); k--) if (/hl\.bind\s*\(/.test(L[k] ?? "")) { start = k; break }
        // walk up through neighbouring one-line binds and loop headers to the comment heading them
        const oneLiner = t => /^\s*(local\s+\w+\s*=\s*)?hl\.bind\s*\(.*\)\s*$/.test(t ?? "")
        let j = start - 1
        while (j >= 0) {
            const t = L[j]
            if (/^\s*(for\b|if\b|else\b)/.test(t) || oneLiner(t)
                || /^\s*local\s+\w+\s*=\s*[^(]*$/.test(t) && !/function/.test(t)) { j--; continue }
            // a blank line between two blocks of one-line binds keeps them together
            if (/^\s*$/.test(t) && oneLiner(L[j - 1])) { j--; continue }
            break
        }
        const comment = j >= 0 && /^\s*--/.test(L[j]) && !/^\s*--\s*hl\.bind/.test(L[j]) ? j : -1
        return { start: start, comment: comment, code: (L[start] ?? "").trim() }
    }
    function cleanComment(t) {
        t = t.replace(/^\s*--+\s*/, "").replace(/:.*$/, "").replace(/\([^)]*\)/g, "").replace(/\s+/g, " ").replace(/[:,.\s]+$/, "").trim()
        return t ? t.charAt(0).toUpperCase() + t.slice(1) : ""
    }
    function dispatcherLabel(b, code) {
        // "hl.dsp.exec_cmd("/home/x/.local/bin/clipboard")" -> "Run clipboard"
        const ex = /exec_cmd\(\s*"([^"]+)"/.exec(code ?? "")
        if (ex) {
            const words = ex[1].trim().split(/\s+/)
            let prog = words[0].replace(/^.*\//, "")
            if (/^(python3?|sh|bash)$/.test(prog) && words[1]) prog = words[1].replace(/^.*\//, "").replace(/\.\w+$/, "")
            return Lang.t("Run ") + prog
        }
        const m = /\(([^)]*)\)/.exec(b.dispatcher)
        const name = m ? m[1] : ""
        return ({ exec_cmd: Lang.t("Run a command"), focus: Lang.t("Focus"), move: Lang.t("Move window"), kill: Lang.t("Force quit window"),
                  close: Lang.t("Close window"), fullscreen: Lang.t("Fullscreen"), float: Lang.t("Float window"), drag: Lang.t("Drag window"),
                  resize: Lang.t("Resize window"), layout: Lang.t("Layout action"), submap: Lang.t("Submap"), exit: Lang.t("Quit Hyprland") })[name]
            ?? (b.dispatcher === "function" ? Lang.t("Lua function") : name || Lang.t("Action"))
    }

    // Rows for the page: one per comment / hl.bind line, each holding its key chips.
    readonly property var bindGroups: {
        const groups = [], byKey = {}
        const f = bindFilter.trim().toLowerCase()
        for (const b of binds) {
            if (b.submap) continue
            const src = bindSource(b)
            const label = b.description || (src && src.comment >= 0 ? cleanComment(configLines[src.comment]) : "") || dispatcherLabel(b, src?.code)
            const gk = b.custom ? "custom" : src ? (src.comment >= 0 ? "c" + src.comment : "l" + src.start) : "x" + b.id
            let g = byKey[gk]
            if (!g) {
                g = byKey[gk] = { key: gk, label: b.custom ? "" : label, custom: !!b.custom,
                                  where: src ? "hyprland.lua:" + (src.start + 1) : "", code: src ? src.code : "",
                                  order: src ? src.start : 1e9, binds: [] }
                groups.push(g)
            }
            g.binds.push(Object.assign({ label: label }, b))
        }
        groups.sort((a, b) => (a.custom - b.custom) || a.order - b.order)
        if (!f) return groups
        return groups.filter(g => g.label.toLowerCase().includes(f) || g.code.toLowerCase().includes(f)
            || g.binds.some(b => b.label.toLowerCase().includes(f) || prettyKeys(b.keys).join(" ").toLowerCase().includes(f)
                                 || (b.command ?? "").toLowerCase().includes(f)))
    }

    function origOf(b) { return b.moved_from || b.id }
    function conflictFor(keys, self) {
        for (const b of binds) {
            if (b.submap || b.disabled) continue
            // rows hold copies of the binds, so compare what they are, not identity
            if (self && sameKeys(b.keys, self.keys) && b.line === self.line && !!b.custom === !!self.custom) continue
            if (sameKeys(b.keys, keys)) return b
        }
        return null
    }
    // new keys for a recorded bind (or a custom one)
    function moveBind(b, keys) {
        if (sameKeys(b.keys, keys)) return
        const other = conflictFor(keys, b)
        if (other) { flash(prettyKeys(keys).join(" + ") + Lang.t(" is taken by “") + Lang.said(other.label || other.description || dispatcherLabel(other)) + "”", true); return }
        if (b.custom) {
            keyCustom = keyCustom.map(c => sameKeys(c.keys, b.keys) ? Object.assign({}, c, { keys: normKeys(keys) }) : c)
        } else {
            const nm = Object.assign({}, keyMoves)
            const orig = origOf(b)
            if (sameKeys(orig, keys)) delete nm[normKeys(orig)]
            else nm[normKeys(orig)] = normKeys(keys)
            keyMoves = nm
        }
        saveKeys(Lang.t("Shortcut changed"))
    }
    function resetBind(b) {
        const other = conflictFor(origOf(b), b)
        if (other) { flash(prettyKeys(origOf(b)).join(" + ") + Lang.t(" is taken by “") + Lang.said(other.label || other.description || dispatcherLabel(other)) + "”", true); return }
        const nm = Object.assign({}, keyMoves); delete nm[normKeys(origOf(b))]; keyMoves = nm
        saveKeys(Lang.t("Shortcut restored"))
    }
    function disableBind(b) {
        if (b.custom) {
            keyCustom = keyCustom.filter(c => !sameKeys(c.keys, b.keys))
            saveKeys(Lang.t("Shortcut removed"))
            return
        }
        const orig = normKeys(origOf(b))
        const nm = Object.assign({}, keyMoves); delete nm[orig]; keyMoves = nm
        if (!keyDisabled.some(k => sameKeys(k, orig))) keyDisabled = keyDisabled.concat([orig])
        saveKeys(Lang.t("Shortcut turned off"))
    }
    function enableBind(b) {
        const other = conflictFor(origOf(b), null)
        if (other) { flash(prettyKeys(origOf(b)).join(" + ") + Lang.t(" is taken by “") + Lang.said(other.label || other.description || dispatcherLabel(other)) + "”", true); return }
        keyDisabled = keyDisabled.filter(k => !sameKeys(k, origOf(b)))
        saveKeys(Lang.t("Shortcut turned back on"))
    }
    function addBind(keys, command, label) {
        const other = conflictFor(keys, null)
        if (other) { flash(prettyKeys(keys).join(" + ") + Lang.t(" is taken by “") + Lang.said(other.label || other.description || dispatcherLabel(other)) + "”", true); return false }
        keyCustom = keyCustom.concat([{ keys: normKeys(keys), command: command, label: label || command }])
        saveKeys(Lang.t("Shortcut added"))
        return true
    }
    function saveKeys(msg) {
        keysMsg = msg
        reloadAfterSave = true
        saveTimer.restart()
    }
    property string keysMsg: ""
    readonly property int keyEditCount: Object.keys(keyMoves).length + keyDisabled.length + keyCustom.length

    function dumpBinds() { dumper.running = true }
    Process {
        id: dumper
        command: ["sh", "-c", 'hyprctl eval "$2" | grep -qx ok && cat "$1"', "sh", app.bindsDump, 'shell_dump("' + app.bindsDump + '")']
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(text)
                    app.binds = list
                    app.bindsAvailable = true
                } catch (e) {
                    console.warn("settings: no bind dump (" + e + "): " + text.slice(0, 200))
                    app.binds = []
                    app.bindsAvailable = false
                }
                app.bindsLoaded = true
            }
        }
    }

    // ---- key capture ---------------------------------------------------------------------
    // While capturing, Hyprland sits in an empty submap so the keys reach this window
    // instead of firing their binds. Super+Escape always leaves it (safety net).
    property var captureFor: null      // the bind being changed, or "new"
    property string newKeys: ""        // captured for the "Add shortcut" form
    function startCapture(target) {
        captureFor = target
        captureTimeout.restart()
        Quickshell.execDetached(["sh", "-c", app.lua
            ? `hyprctl eval 'hl.define_submap("shellcap", function() hl.bind("SUPER + Escape", hl.dsp.submap("reset")) end)' >/dev/null; hyprctl dispatch 'hl.dsp.submap("shellcap")' >/dev/null`
            : "hyprctl dispatch submap shellcap >/dev/null"])
        capturer.forceActiveFocus()
    }
    function endCapture() {
        if (captureFor === null) return
        captureFor = null
        captureTimeout.stop()
        Quickshell.execDetached(app.lua ? ["hyprctl", "dispatch", 'hl.dsp.submap("reset")'] : ["hyprctl", "dispatch", "submap", "reset"])
        content.forceActiveFocus()
    }
    function captured(keys) {
        const t = captureFor
        endCapture()
        if (t === "new") newKeys = keys
        else if (t) moveBind(t, keys)
    }
    Timer { id: captureTimeout; interval: 10000; onTriggered: app.endCapture() }

    function keyName(e) { return Format.keyName(e) }
    function modsOf(m) { return Format.modsOf(m) }
    property var heldMods: []

    // ---- read the live values -----------------------------------------------------------
    Process {
        id: reader
        command: ["sh", "-c", 'for o in "$@"; do printf "%s\\t" "$o"; hyprctl getoption "$o" -j 2>/dev/null | tr -d "\\n"; echo; done', "sh"]
            .concat(app.allKeys.map(k => k.replace(/\./g, ":")))
        stdout: StdioCollector {
            onStreamFinished: {
                const nv = Object.assign({}, app.values)
                for (const line of text.split("\n")) {
                    const tab = line.indexOf("\t")
                    if (tab < 0) continue
                    const key = line.slice(0, tab).replace(/:/g, ".")
                    try {
                        const o = JSON.parse(line.slice(tab + 1))
                        if ("int" in o) nv[key] = app.itemFor(key)?.type === "bool" ? o.int !== 0 : o.int     // older versions report 0 and 1
                        else if ("float" in o) nv[key] = Math.round(o.float * 1000) / 1000
                        else if ("bool" in o) nv[key] = o.bool
                        else if ("str" in o) nv[key] = o.str === "[[EMPTY]]" ? "" : o.str
                        else if ("css" in o) nv[key] = Number(String(o.css).split(" ")[0])
                        else if ("vec2" in o) nv[key] = o.vec2
                    } catch (e) { /* option unknown to this Hyprland version: row stays hidden */ }
                }
                app.values = nv
                app.loaded = true
            }
        }
    }
    function readValues() { reader.running = true }

    Process {
        id: monitorsProc
        property var list: []
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: { try { monitorsProc.list = JSON.parse(text) } catch (e) { monitorsProc.list = [] } }
        }
    }

    // ---- live apply ---------------------------------------------------------------------
    // Slider drags change many values per second; they are coalesced into one
    // hyprctl call at a time.
    property var pending: ({})
    property var inFlight: ({})
    property var prior: ({})        // what was saved for a key before a change Hyprland hasn't taken yet
    Timer {
        id: applyTimer
        interval: 30
        onTriggered: app.flush()
    }
    function flush() {
        if (applier.running) { applyTimer.restart(); return }
        const keys = Object.keys(pending)
        if (keys.length === 0) return
        inFlight = pending
        pending = ({})
        if (lua) {
            applier.command = ["hyprctl", "eval", "hl.config(" + Format.luaTable(Format.nest(inFlight), "") + ")"]
        } else {
            applier.command = ["hyprctl", "--batch", keys.map(k => "keyword " + k.replace(/\./g, ":") + " " + Format.confVal(inFlight[k])).join(" ; ")]
        }
        applier.running = true
    }
    Process {
        id: applier
        stdout: StdioCollector { id: applyOut }
        stderr: StdioCollector { id: applyErr }
        onExited: (code) => {
            const out = (applyOut.text + applyErr.text).trim()
            const bad = code !== 0 || /^error|unknown|invalid/im.test(out)
            if (bad) {
                // Hyprland refused it: what was saved before stays, and the real value is shown again
                const no = Object.assign({}, app.overrides)
                const nb = Object.assign({}, app.bases)
                for (const k of Object.keys(app.inFlight)) {
                    if (app.pending.hasOwnProperty(k)) continue
                    const was = app.prior[k] ?? []
                    if (was[0] === undefined) delete no[k]; else no[k] = was[0]
                    if (was[1] === undefined) delete nb[k]; else nb[k] = was[1]
                }
                app.overrides = no
                app.bases = nb
                saveTimer.restart()
                app.flash(out.replace(/^error:\s*/i, "").replace(/^.*?:\d+:\s*/, "") || Lang.t("Value not accepted"), true)
                app.readValues()
            }
            for (const k of Object.keys(app.inFlight)) if (!app.pending.hasOwnProperty(k)) delete app.prior[k]
            app.inFlight = ({})
            if (Object.keys(app.pending).length) applyTimer.restart()
        }
    }

    property string written: ""        // our file as this window last read or wrote it
    property string unreadable: ""     // its text when it wasn't valid; kept as .broken before a change replaces it
    function takeSaved(text) {
        written = text || " "
        var d = {}
        unreadable = ""
        try { d = JSON.parse(text || "{}") }
        catch (e) { console.warn("shell-settings.json:", e.message); unreadable = text }
        d = Format.clean(d)
        overrides = d.overrides
        bases = d.original
        keyMoves = d.keybinds.moves
        keyDisabled = d.keybinds.disabled
        keyCustom = d.keybinds.custom
    }

    // ---- save ---------------------------------------------------------------------------
    property bool reloadAfterSave: false
    Timer {
        id: saveTimer
        interval: 450
        onTriggered: app.save()
    }
    function save() {
        const data = { overrides: overrides, original: bases, keybinds: { moves: keyMoves, disabled: keyDisabled, custom: keyCustom } }
        if (unreadable) Quickshell.execDetached(["sh", "-c", 'printf %s "$1" > "$2"', "sh", unreadable, dataFile + ".broken"])
        unreadable = ""
        written = JSON.stringify(data, null, 2) + "\n"
        dataView.setText(written)
        if (lua) Quickshell.execDetached(["sh", "-c", 'cmp -s "$1" "$2" || { cp -f "$1" "$2.new" && mv -f "$2.new" "$2"; }', "sh", preSource, preFile])
        outView.setText(lua ? Format.luaFile(data) : Format.confFile(data))
        if (reloadAfterSave) {
            // outView.onSaved runs the reload
        } else if (Object.keys(overrides).length) {
            flash(included ? Lang.t("Saved") : Lang.t("Applied until restart"), false)
        }
    }
    // Resetting needs a reload so the hand-written config (or Hyprland's default) comes back.
    Process {
        id: reloader
        command: ["hyprctl", "reload"]
        onExited: {
            app.flash(app.keysMsg || Lang.t("Restored"), false)
            app.keysMsg = ""
            reloadRead.restart()
        }
    }
    Timer { id: reloadRead; interval: 250; onTriggered: { app.readValues(); app.dumpBinds() } }
    // once whoever wrote our file has had Hyprland load it
    Timer { id: outsideRead; interval: 1500; onTriggered: { app.readValues(); app.dumpBinds() } }

    // Appends the one line that makes the main config load our file.
    function makePermanent() {
        const plain = hyprDir === home + "/.config/hypr"
        const at = name => plain ? 'os.getenv("HOME") .. "/.config/hypr/' + name + '"' : Format.luaVal(hyprDir + "/" + name)
        const tail = includedEnd ? "" : lua
            ? '\n-- Settings from the shell\'s Settings window. Keep this at the end so they win.\npcall(dofile, ' + at("shell-settings.lua") + ')\n'
            : "\n# Settings from the shell's Settings window. Keep this at the end so they win.\nsource = " + (plain ? "~/.config/hypr" : hyprDir) + "/shell-settings.conf\n"
        const head = includedPre ? ""
            : '-- Shell Settings preamble: records binds so the Settings window can list and move them. Keep this first.\npcall(dofile, ' + at("shell-settings-pre.lua") + ')\n\n'
        save()
        // whole or not at all; a symlinked config keeps its link
        includer.command = ["sh", "-c", '[ -n "$4" ] && cp -f "$4" "$5"; f=$(readlink -f "$3") && t=$(mktemp "$f.XXXXXX") || exit 1; '
            + '{ [ ! -e "$f" ] || cp -p "$f" "$t"; } && { printf "%s" "$1"; [ ! -e "$f" ] || cat "$f"; printf "%s" "$2"; } > "$t" && mv -f "$t" "$f" || { rm -f "$t"; exit 1; }',
            "sh", head, tail, mainConfig, lua ? preSource : "", preFile]
        includer.running = true
    }
    Process {
        id: includer
        onExited: (code) => {
            app.flash(code === 0 ? Lang.t("Saved for good") : Lang.t("Couldn't write ") + app.mainConfig, code !== 0)
            // load it now too (the window rule etc.); a Lua config isn't auto-reloaded on every edit
            // a full reload so the preamble sees every bind from the start
            if (code === 0) reloader.running = true
        }
    }

    Component.onCompleted: {
        Quickshell.watchFiles = false     // an update or a restored backup changes files next to this one; a reload would end it halfway
        takeSaved(dataView.text() ?? "")
        luaText = luaConf.text() ?? ""
        readValues()
        dumpBinds()
        monitorsProc.running = true
    }

    // ---- themes ---------------------------------------------------------------------------
    property var themesInfo: ({})
    readonly property string themeHelper: Quickshell.shellPath("theme-picker/themes.py")
    // switched from the bar or a terminal meanwhile
    FileView { path: Quickshell.env("HOME") + "/.cache/theme/current-name"; watchChanges: true; printErrors: false; onFileChanged: app.listThemes() }
    function listThemes() { themeList.running = false; themeList.running = true }
    function wearTheme(name) {
        if (themeApply.running || name === themesInfo.current) return
        themeApply.command = ["python3", themeHelper, "apply", name]
        themeApply.running = true
        themesInfo = Object.assign({}, themesInfo, { current: name })
    }
    Process {
        id: themeList
        running: true
        command: ["python3", app.themeHelper, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const r = JSON.parse(text)
                    if (r.error) throw new Error(r.error)
                    r.themes.sort((a, b) => a.title.localeCompare(b.title))
                    if (themeApply.running) r.current = app.themesInfo.current
                    app.themesInfo = r
                } catch (e) { if (text) console.warn("themes:", e.message) }
            }
        }
    }
    Process {
        id: themeApply
        stdout: StdioCollector { onStreamFinished: { try { const r = JSON.parse(text); if (r.error) app.flash(Lang.said(r.error), true) } catch (e) {} } }
        onExited: app.listThemes()
    }
    // yin takes the place of the built-in player, once it is fetched and built
    readonly property bool offerYin: themesInfo.yin !== undefined
        && (["", "shell"].includes(ShellConfig.wallpaper) && themesInfo.player === "shell" || ShellConfig.wallpaper === "yin" && !themesInfo.yin)
    property string yinNote: ""
    function useYin() {
        if (themesInfo.yin === "built") { set("shell.wallpaper", "yin"); return }
        yinNote = Lang.t("Starting")
        yinGet.running = true
    }
    Process {
        id: yinGet
        command: ["python3", Quickshell.shellPath("setup.py"), "yin"]
        stdout: SplitParser {
            onRead: line => {
                var m
                try { m = JSON.parse(line) } catch (e) { return }
                if (m.step === "end") return
                if (m.state === "fail") app.flash(Lang.said(m.note), true)
                else if (m.state === "done" && m.step === "yin") app.set("shell.wallpaper", "yin")
                else if (m.note) app.yinNote = Lang.said(m.note)
            }
        }
        onExited: { app.yinNote = ""; app.listThemes() }
    }
    // the window's look, for parts it shares with the setup wizard
    QtObject {
        id: kit
        readonly property string font: SettingsUi.font
        readonly property string icons: SettingsUi.iconFont
        readonly property color text: SettingsUi.text
        readonly property color dim: SettingsUi.textDim
        readonly property color faint: SettingsUi.textFaint
        readonly property color accent: SettingsUi.accent
        readonly property color accentDeep: SettingsUi.accentDeep
        readonly property color line: SettingsUi.line
        readonly property color warn: SettingsUi.warn
        readonly property color bad: SettingsUi.danger
        readonly property color room: Qt.darker(SettingsUi.bgTint, 2.4)
        readonly property color ink: Qt.darker(SettingsUi.accent, 3.6)
        function a(c, v) { return SettingsUi.alpha(c, v) }
        function g(cp) { return SettingsUi.glyph(cp) }
    }

    // ---- Admin page (admin.py) ------------------------------------------------------------
    property var admin: ({})
    readonly property bool maintainer: admin.maintainer === true
    FileView { id: firstBoot; path: Quickshell.shellPath("scripts/first-boot"); blockLoading: true; printErrors: false }    // not in a release
    property string adminBusy: ""      // the action under way
    onPageChanged: {
        if (page === "admin") adminRun("status")
        else if (page === "display") monitorsProc.running = true
    }
    property var adminNext: null      // asked for while the status was being read
    function adminRun(action, arg) {
        if (adminBusy === "status" && action !== "status") adminNext = [action, arg]
        if (adminBusy !== "") return
        adminBusy = action
        adminProc.command = ["python3", Quickshell.shellPath("admin.py"), action].concat(arg ? [arg] : [])
        adminProc.running = true
    }
    Process {
        id: adminProc
        stdout: StdioCollector {
            onStreamFinished: {
                const action = app.adminBusy
                app.adminBusy = ""
                var r
                try { r = JSON.parse(text) } catch (e) { r = { error: "admin.py failed" } }
                if (action === "status" && !r.error) app.admin = r
                if (app.adminNext) {
                    const next = app.adminNext
                    app.adminNext = null
                    Qt.callLater(() => app.adminRun(...next))
                    return
                }
                if (action === "status" && !r.error) return
                if (r.error) app.flash(Lang.said(r.error), true)
                else if (action === "check") app.flash(r.updates ? r.updates + (r.updates === 1 ? Lang.t(" update") : Lang.t(" updates")) : Lang.t("Up to date"), false)
                else if (r.message) app.flash(r.message, false)
                // run() again only once this process has let go
                if (action !== "status") Qt.callLater(() => app.adminRun("status"))
            }
        }
    }

    // ---- IPC + raising ------------------------------------------------------------------
    IpcHandler {
        target: "settings"
        function raise(): void { app.show() }
        function open(page: string): void { if (app.pages.some(p => p.id === page)) app.page = page; app.show() }
        function quit(): void { app.quit() }
        // switch page without raising/focusing the window
        function page(name: string): void { if (app.pages.some(p => p.id === name)) app.page = name }
    }
    function show() {
        win.visible = true
        focuser.running = true
    }
    // Qt.quit() has no receiver in Quickshell (the process would linger without a
    // window and swallow the menu's "raise"). Saves first, then ends this process only.
    function quit() {
        content.forceActiveFocus()      // takes what is still being typed
        endCapture()
        if (saveTimer.running) { saveTimer.stop(); save() }
        win.visible = false
        finish()
    }
    // closed while yin was being built, a backup restored or a theme put on: that is finished first
    function finish() {
        if (!win.visible && !yinGet.running && !themeApply.running && !adminNext && ["", "status", "check"].includes(adminBusy)) quitter.running = true
    }
    Connections { target: yinGet; function onExited() { app.finish() } }
    Connections { target: themeApply; function onExited() { app.finish() } }
    Connections { target: adminProc; function onExited() { app.finish() } }
    Process {
        id: quitter
        command: ["sh", "-c", "sleep 0.3; kill -TERM $PPID"]
    }
    Process {
        id: focuser
        command: app.lua
            ? ["hyprctl", "dispatch", 'hl.dsp.focus({ window = "title:^' + app.windowTitle + '$" })']
            : ["hyprctl", "dispatch", "focuswindow", "title:^" + app.windowTitle + "$"]
    }

    // ---- window -------------------------------------------------------------------------
    FloatingWindow {
        id: win
        title: app.windowTitle
        color: "transparent"
        implicitWidth: 1000
        implicitHeight: 700
        minimumSize: Qt.size(760, 520)
        onClosed: app.quit()

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: SettingsUi.mix(SettingsUi.glassThin, SettingsUi.alpha(SettingsUi.accentDeep, 0.5), 0.35) }
                GradientStop { position: 0.55; color: SettingsUi.glassThin }
            }
        }

        Item {
            id: content
            anchors.fill: parent
            focus: true
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Escape || (e.key === Qt.Key_W && (e.modifiers & Qt.ControlModifier))) { app.quit(); e.accepted = true }
                else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) {
                    const i = app.navPages.findIndex(p => p.id === app.navPage)
                    const n = app.navPages.length
                    app.page = app.navPages[(i + (e.key === Qt.Key_Backtab ? n - 1 : 1)) % n].id
                    e.accepted = true
                }
            }
            MouseArea { anchors.fill: parent; onClicked: { app.endCapture(); content.forceActiveFocus() } }

            // Takes the keys while a shortcut is being recorded (Hyprland is in the empty
            // "shellcap" submap then, so even bound combos arrive here).
            Item {
                id: capturer
                Keys.onPressed: (e) => {
                    e.accepted = true
                    if (app.captureFor === null) return
                    const mods = app.modsOf(e.modifiers)
                    const modKeys = [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R,
                                     Qt.Key_AltGr, Qt.Key_Hyper_L, Qt.Key_Hyper_R, Qt.Key_CapsLock, Qt.Key_NumLock]
                    if (modKeys.indexOf(e.key) >= 0) { app.heldMods = mods; return }
                    if (e.key === Qt.Key_Escape && mods.length === 0) { app.endCapture(); return }
                    const name = app.keyName(e)
                    if (!name) return
                    app.heldMods = []
                    app.captured(mods.concat([name]).join(" + "))
                }
                Keys.onReleased: (e) => { e.accepted = true; app.heldMods = app.modsOf(e.modifiers) }
                onActiveFocusChanged: if (!activeFocus && app.captureFor !== null) app.endCapture()
            }

            // ---- sidebar --------------------------------------------------------------
            Rectangle {
                id: nav
                x: 10
                y: 10
                width: 236
                height: parent.height - 20
                radius: 18
                color: SettingsUi.panel
                border.width: 1
                border.color: SettingsUi.alpha(SettingsUi.text, 0.07)

                Row {
                    x: 16
                    y: 18
                    spacing: 12
                    Item {
                        width: 36
                        height: 36
                        Rectangle {
                            anchors.centerIn: parent
                            width: 32; height: 32; radius: 11
                            color: SettingsUi.accent
                            opacity: 0.55
                            scale: 1.3
                            layer.enabled: true
                            layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 24 }
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 11
                            gradient: Gradient {
                                GradientStop { position: 0; color: SettingsUi.accent }
                                GradientStop { position: 1; color: SettingsUi.accentDeep }
                            }
                            Text {
                                anchors.centerIn: parent
                                text: SettingsUi.glyph(0xF0493)
                                font.family: SettingsUi.iconFont
                                font.pixelSize: 20
                                color: Qt.darker(SettingsUi.accent, 3.2)
                                rotation: cogSpin.value
                            }
                        }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            text: Lang.t("Settings")
                            font.family: SettingsUi.font
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            color: SettingsUi.text
                        }
                    }
                }
                // the cog turns a little on every change
                Spring { id: cogSpin; omega: 9; zeta: 0.6 }
                Connections {
                    target: app
                    function onOverridesChanged() { cogSpin.target += 60 }
                }

                Column {
                    id: navCol
                    x: 8
                    y: 78
                    width: parent.width - 16
                    spacing: 2

                    // gliding highlight behind the current page
                    Spring { id: hiY; omega: 20; zeta: 0.82; target: app.navPages.findIndex(p => p.id === app.navPage) * 42 }

                    Repeater {
                        model: app.navPages
                        NavRow {
                            required property var modelData
                            width: navCol.width
                            pageData: modelData
                        }
                    }
                }
                Rectangle {
                    x: 8
                    y: navCol.y + hiY.value
                    z: -1
                    width: navCol.width
                    height: 40
                    radius: 12
                    color: SettingsUi.alpha(SettingsUi.accent, 0.16)
                    border.width: 1
                    border.color: SettingsUi.alpha(SettingsUi.accent, 0.4)
                    layer.enabled: true
                    layer.effect: MultiEffect { shadowEnabled: true; shadowColor: SettingsUi.accent; shadowBlur: 0.7; shadowOpacity: 0.45; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
                }

                // reset everything this window changed
                Btn {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 16
                    visible: Object.keys(app.overrides).length > 0 || app.keyEditCount > 0
                    glyph: SettingsUi.glyph(0xF0450)
                    text: resetArm.running ? Lang.t("Reset all?") : Lang.t("Reset all")
                    danger: resetArm.running
                    onClicked: {
                        if (resetArm.running) { resetArm.stop(); app.resetAll() }
                        else resetArm.start()
                    }
                    Timer { id: resetArm; interval: 3000 }
                }
            }

            // ---- page -----------------------------------------------------------------
            Item {
                id: pane
                anchors.left: nav.right
                anchors.leftMargin: 10
                anchors.right: parent.right
                anchors.rightMargin: 10
                y: 10
                height: parent.height - 20

                Spring { id: pageIn; omega: 16; zeta: 0.9; target: 1 }
                Connections {
                    target: app
                    function onPageChanged() { pageIn.value = 0; pageIn.velocity = 0; flick.contentY = 0 }
                }

                Item {
                    id: header
                    width: parent.width
                    height: 60
                    opacity: pageIn.value
                    // sub-page: "‹" back to the parent page
                    Rectangle {
                        id: back
                        visible: !!app.current.parent
                        x: 12
                        y: 13
                        width: visible ? 34 : 0
                        height: 34
                        radius: 17
                        color: SettingsUi.alpha(SettingsUi.text, backM.containsMouse ? 0.12 : 0.06)
                        scale: backM.pressed ? 0.9 : 1
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                        Text {
                            anchors.centerIn: parent
                            text: SettingsUi.glyph(0xF0141)
                            font.family: SettingsUi.iconFont
                            font.pixelSize: 20
                            color: SettingsUi.text
                        }
                        MouseArea { id: backM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { app.endCapture(); app.page = app.current.parent } }
                    }
                    Text {
                        id: title
                        x: back.visible ? back.x + back.width + 10 : 18
                        y: 14
                        text: app.current.label
                        font.family: SettingsUi.font
                        font.pixelSize: 24
                        font.weight: Font.Bold
                        color: SettingsUi.text
                    }
                }

                // not loaded at login yet: offer to add the include line
                Rectangle {
                    id: banner
                    anchors.top: header.bottom
                    x: 8
                    width: parent.width - 16
                    height: visible ? 58 : 0
                    visible: app.loaded && !app.included && !["shell", "themes", "admin"].includes(app.page)
                    radius: 14
                    color: SettingsUi.alpha(SettingsUi.warn, 0.10)
                    border.width: 1
                    border.color: SettingsUi.alpha(SettingsUi.warn, 0.35)
                    Text {
                        id: warnGlyph
                        x: 16
                        anchors.verticalCenter: parent.verticalCenter
                        text: SettingsUi.glyph(0xF0026)
                        font.family: SettingsUi.iconFont
                        font.pixelSize: 20
                        color: SettingsUi.warn
                    }
                    Column {
                        anchors.left: warnGlyph.right
                        anchors.leftMargin: 12
                        anchors.right: permBtn.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            width: parent.width
                            text: Lang.t("Changes won't survive a restart")
                            elide: Text.ElideRight
                            font.family: SettingsUi.font
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: SettingsUi.text
                        }
                        Text {
                            width: parent.width
                            text: Lang.t("Not loaded by ") + app.mainConfig.replace(app.home, "~")
                            elide: Text.ElideRight
                            font.family: SettingsUi.font
                            font.pixelSize: 12
                            color: SettingsUi.textDim
                        }
                    }
                    Btn {
                        id: permBtn
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        primary: true
                        text: Lang.t("Make permanent")
                        onClicked: app.makePermanent()
                    }
                }

                Flickable {
                    id: flick
                    anchors.top: banner.bottom
                    anchors.topMargin: banner.visible ? 8 : 0
                    anchors.bottom: parent.bottom
                    width: parent.width
                    clip: true
                    contentHeight: body.implicitHeight + 24
                    boundsBehavior: Flickable.StopAtBounds
                    flickDeceleration: 4000
                    maximumFlickVelocity: 5000
                    opacity: pageIn.value
                    transform: Translate { y: (1 - pageIn.value) * 14 }

                    Column {
                        id: body
                        x: 8
                        width: flick.width - 16
                        spacing: 0

                        Repeater {
                            model: app.current.items.filter(it => (app.maintainer || !it.maintainer) && (firstBoot.loaded || !it.firstBoot) && !(it.internal && app.themesInfo.external) && (!it.yin || app.offerYin))
                            Loader {
                                required property var modelData
                                required property int index
                                width: body.width
                                sourceComponent: modelData.keybinds ? keybindsComp
                                    : modelData.studio ? studioComp
                                    : modelData.yin ? yinComp
                                    : modelData.head ? headComp
                                    : modelData.monitors ? monitorsComp
                                    : modelData.about ? aboutComp
                                    : modelData.admin === "backups" ? backupsComp
                                    : modelData.admin ? adminComp
                                    : modelData.action ? actionComp
                                    : settingComp
                                onLoaded: { item.data_ = modelData; item.first = index === 0 }
                            }
                        }
                    }
                }

                // scroll indicator
                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: 2
                    y: flick.y + flick.visibleArea.yPosition * flick.height
                    width: 3
                    height: flick.visibleArea.heightRatio * flick.height
                    radius: 2
                    color: SettingsUi.alpha(SettingsUi.text, 0.25)
                    visible: flick.contentHeight > flick.height + 1
                    opacity: flick.moving ? 1 : 0.35
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }

                // status toast
                Rectangle {
                    id: toast
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 14 - 8 * (1 - toastS.value)
                    opacity: toastS.value
                    visible: opacity > 0.01
                    width: Math.min(parent.width - 40, toastRow.implicitWidth + 32)
                    height: 38
                    radius: 19
                    color: SettingsUi.alpha(Qt.darker(SettingsUi.bgTint, 3), 0.85)
                    border.width: 1
                    border.color: app.statusError ? SettingsUi.alpha(SettingsUi.danger, 0.6) : SettingsUi.alpha(SettingsUi.accent, 0.45)
                    Spring { id: toastS; omega: 18; zeta: 0.85; target: app.status !== "" ? 1 : 0 }
                    Row {
                        id: toastRow
                        anchors.centerIn: parent
                        spacing: 8
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: SettingsUi.glyph(app.statusError ? 0xF0028 : 0xF012C)
                            font.family: SettingsUi.iconFont
                            font.pixelSize: 16
                            color: app.statusError ? SettingsUi.danger : SettingsUi.accent
                        }
                        Text {
                            textFormat: Text.PlainText
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, toast.parent.width - 100)
                            elide: Text.ElideRight
                            text: app.status
                            font.family: SettingsUi.font
                            font.pixelSize: 13
                            color: SettingsUi.text
                        }
                    }
                }
            }
        }
    }

    // ---- row kinds --------------------------------------------------------------------
    Component {
        id: headComp
        Item {
            property var data_: ({})
            property bool first: false
            height: first ? 30 : 46
            Text {
                x: 10
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                text: (parent.data_.head ?? "").toUpperCase()
                font.family: SettingsUi.font
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 1.2
                color: SettingsUi.alpha(SettingsUi.accent, 0.9)
            }
        }
    }

    Component {
        id: studioComp
        Item {
            property var data_: ({})
            property bool first: false
            height: maker.implicitHeight + 14
            ThemeStudio {
                id: maker
                x: 6
                y: 6
                width: parent.width - 12
                ui: kit
                room: flick.height - 20
                themes: app.themesInfo.themes ?? []
                current: app.themesInfo.current ?? ""
                busy: themeApply.running
                onPicked: name => app.wearTheme(name)
                onChanged: name => app.listThemes()
                onModeChanged: flick.contentY = 0
            }
        }
    }

    Component {
        id: settingComp
        SettingRow {}
    }

    Component {
        id: yinComp
        Card {
            property var data_: ({})
            property bool first: false
            height: 68
            RowText {
                anchors.verticalCenterOffset: -2
                anchors.right: yinBtn.left
                label: Lang.t("yin is much lighter")
                desc: app.yinNote || Lang.t("About half the CPU and memory")
            }
            Btn {
                id: yinBtn
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                primary: true
                enabled: !yinGet.running
                opacity: enabled ? 1 : 0.5
                text: yinGet.running ? Lang.t("Fetching") : app.themesInfo.yin === "built" ? Lang.t("Use yin") : Lang.t("Fetch")
                onClicked: app.useYin()
            }
        }
    }

    Component {
        id: actionComp
        Card {
            id: ac
            property var data_: ({})
            property bool first: false
            height: 68
            RowText {
                anchors.verticalCenterOffset: -2
                anchors.right: acBtn.left
                label: ac.data_.label ?? ""
                desc: ac.data_.action === "keybinds"
                    ? (app.bindsAvailable
                        ? app.binds.filter(b => !b.submap && !b.disabled).length + Lang.t(" shortcuts") : "")
                    : ac.data_.desc ?? ""
            }
            Btn {
                id: acBtn
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: ac.data_.button ?? Lang.t("Open")
                onClicked: {
                    if (ac.data_.action === "keybinds") app.page = "keys"
                    else if (ac.data_.action === "setup") {
                        // the wizard writes the same files, so this window makes way
                        Quickshell.execDetached(["qs", "-n", "-d", "-p", Quickshell.shellPath("setup.qml")])
                        app.quit()
                    }
                    else if (ac.data_.action === "firstboot") {
                        // a new user's first login, in a sealed off session of its own
                        Quickshell.execDetached({ command: [Quickshell.shellPath("scripts/first-boot")], environment: ShellConfig.appEnv })
                        app.quit()
                    }
                }
            }
        }
    }

    Component {
        id: adminComp
        Card {
            id: ad
            property var data_: ({})
            property bool first: false
            readonly property string what: data_.admin ?? ""
            readonly property var st: app.admin
            readonly property bool known: st.version !== undefined
            readonly property var missing: st.missing ?? []
            RowText {
                anchors.verticalCenterOffset: -2
                anchors.right: adBtns.left
                label: ({ version: Lang.t("Version"), bar: Lang.t("Status"), health: Lang.t("Health"), log: Lang.t("Log"), export: Lang.t("Export") })[ad.what] ?? ""
                desc: !ad.known ? "" : ad.what === "version" ? (ad.st.clone ? ad.st.version + (ad.st.updates ? Lang.t("  ·  new: ") + ad.st.latest : "")
                                               : app.maintainer ? Lang.t("Working copy") : Lang.t("Not installed with git"))
                    : ad.what === "bar" ? (ad.st.running ? Lang.t("Running") : Lang.t("Stopped"))
                    : ad.what === "health" ? (ad.missing.length ? Lang.t("Missing: ") + ad.missing.join(", ") : Lang.t("All good"))
                    : ad.what === "log" ? (ad.st.errors ? ad.st.errors + (ad.st.errors === 1 ? Lang.t(" error") : Lang.t(" errors")) : Lang.t("No errors"))
                    : "~/gentoolarp-shell"
            }
            Row {
                id: adBtns
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -2
                spacing: 8
                enabled: app.adminBusy === "" || app.adminBusy === "status"
                opacity: enabled ? 1 : 0.5
                Btn {
                    visible: ad.what === "version" && ad.st.clone === true
                    primary: ad.st.updates > 0
                    text: app.adminBusy === "check" ? Lang.t("Checking…") : app.adminBusy === "update" ? Lang.t("Updating…") : ad.st.updates > 0 ? Lang.t("Update") : Lang.t("Check")
                    onClicked: app.adminRun(ad.st.updates > 0 ? "update" : "check")
                }
                Btn { visible: ad.what === "bar"; text: Lang.t("Reload"); onClicked: app.adminRun("reload") }
                Btn { visible: ad.what === "bar"; text: Lang.t("Restart"); onClicked: app.adminRun("restart") }
                Btn {
                    visible: ad.what === "log"
                    text: Lang.t("Open")
                    onClicked: Quickshell.execDetached({ environment: ShellConfig.appEnv,
                        command: ["sh", "-c", ShellConfig.terminalScript, "sh", ShellConfig.terminal,
                                  "qs", "-p", Quickshell.shellPath("shell.qml"), "log", "-f"] })
                }
                Btn { visible: ad.what === "export"; text: Lang.t("Export"); onClicked: app.adminRun("export") }
            }
        }
    }

    Component {
        id: backupsComp
        Column {
            id: bks
            property var data_: ({})
            property bool first: false
            readonly property var list: app.admin.backups ?? []
            Repeater {
                model: [null].concat(bks.list)
                Card {
                    id: bk
                    required property var modelData
                    property bool sure: false
                    width: bks.width
                    height: 58
                    RowText {
                        anchors.verticalCenterOffset: -2
                        anchors.right: bkBtn.left
                        label: bk.modelData ? bk.modelData.label : bks.list.length ? Lang.t("New backup") : Lang.t("No backups")
                    }
                    Btn {
                        id: bkBtn
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -2
                        enabled: app.adminBusy === "" || app.adminBusy === "status"
                        opacity: enabled ? 1 : 0.5
                        danger: bk.sure
                        text: !bk.modelData ? Lang.t("Back up") : bk.sure ? Lang.t("Restore?") : Lang.t("Restore")
                        onClicked: {
                            if (!bk.modelData) app.adminRun("backup")
                            else if (bk.sure) { bk.sure = false; app.adminRun("restore", bk.modelData.name) }
                            else { bk.sure = true; unsure.restart() }
                        }
                    }
                    Timer { id: unsure; interval: 3000; onTriggered: bk.sure = false }
                }
            }
        }
    }

    Component {
        id: monitorsComp
        Card {
            property var data_: ({})
            property bool first: false
            height: monCol.implicitHeight + 20
            Column {
                id: monCol
                x: 0
                y: 8
                width: parent.width
                Repeater {
                    model: monitorsProc.list
                    Item {
                        required property var modelData
                        width: monCol.width
                        height: 54
                        Text {
                            id: monGlyph
                            x: 18
                            anchors.verticalCenter: parent.verticalCenter
                            text: SettingsUi.glyph(0xF0379)
                            font.family: SettingsUi.iconFont
                            font.pixelSize: 22
                            color: modelData.focused ? SettingsUi.accent : SettingsUi.textDim
                        }
                        Column {
                            anchors.left: monGlyph.right
                            anchors.leftMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                textFormat: Text.PlainText
                                text: (modelData.make + " " + modelData.model).trim() || modelData.name
                                font.family: SettingsUi.font
                                font.pixelSize: 14
                                color: SettingsUi.text
                            }
                            Text {
                                textFormat: Text.PlainText
                                text: modelData.name + "  ·  " + modelData.width + "×" + modelData.height
                                    + " @ " + Math.round(modelData.refreshRate) + Lang.t(" Hz  ·  scale ") + Number(modelData.scale).toFixed(2).replace(/\.?0+$/, "")
                                    + (modelData.vrr ? "  ·  VRR" : "")
                                font.family: SettingsUi.font
                                font.pixelSize: 12
                                color: SettingsUi.textFaint
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: aboutComp
        Card {
            id: ab
            property var data_: ({})
            property bool first: false
            height: abCol.implicitHeight + 32
            Column {
                id: abCol
                x: 18
                y: 14
                width: parent.width - 36
                spacing: 8
                Rectangle {
                    width: pathT.implicitWidth + 20
                    height: 30
                    radius: 9
                    color: SettingsUi.alpha(SettingsUi.text, 0.06)
                    Text {
                        id: pathT
                        anchors.centerIn: parent
                        text: app.outFile.replace(app.home, "~")
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 12
                        color: SettingsUi.text
                    }
                }
            }
        }
    }

    Component {
        id: keybindsComp
        Column {
            id: kc
            property var data_: ({})
            property bool first: false
            spacing: 0

            // needs the preamble (Lua configs only)
            Card {
                width: kc.width
                visible: app.bindsLoaded && !app.bindsAvailable
                height: visible ? needT.implicitHeight + 36 : 0
                Text {
                    id: needT
                    x: 18
                    y: 16
                    width: parent.width - 36
                    wrapMode: Text.Wrap
                    text: app.lua
                        ? Lang.t("Press “Make permanent” to list your shortcuts.")
                        : Lang.t("Needs a Lua config (hyprland.lua).")
                    font.family: SettingsUi.font
                    font.pixelSize: 13
                    color: SettingsUi.textDim
                }
            }

            // search + add
            Item {
                width: kc.width
                height: app.bindsAvailable ? 52 : 0
                visible: app.bindsAvailable
                Rectangle {
                    id: search
                    y: 4
                    width: parent.width - addBtn.width - 10
                    height: 38
                    radius: 12
                    color: SettingsUi.alpha(SettingsUi.text, sf.activeFocus ? 0.10 : 0.06)
                    border.width: 1
                    border.color: sf.activeFocus ? SettingsUi.alpha(SettingsUi.accent, 0.6) : SettingsUi.alpha(SettingsUi.text, 0.07)
                    Text {
                        id: sg
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: SettingsUi.glyph(0xF0349)
                        font.family: SettingsUi.iconFont
                        font.pixelSize: 16
                        color: sf.activeFocus ? SettingsUi.accent : SettingsUi.textFaint
                    }
                    TextInput {
                        id: sf
                        anchors.left: sg.right
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: app.bindFilter
                        onTextEdited: app.bindFilter = text
                        font.family: SettingsUi.font
                        font.pixelSize: 13
                        color: SettingsUi.text
                        selectionColor: SettingsUi.alpha(SettingsUi.accent, 0.5)
                        selectByMouse: true
                        clip: true
                        Keys.onEscapePressed: { app.bindFilter = ""; content.forceActiveFocus() }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !sf.text
                            text: Lang.t("Search")
                            font: sf.font
                            color: SettingsUi.textFaint
                        }
                    }
                }
                Btn {
                    id: addBtn
                    anchors.right: parent.right
                    y: 5
                    glyph: SettingsUi.glyph(adder.open ? 0xF0156 : 0xF0415)
                    text: adder.open ? Lang.t("Cancel") : Lang.t("Add shortcut")
                    onClicked: { adder.open = !adder.open; app.newKeys = ""; if (app.captureFor === "new") app.endCapture() }
                }
            }

            // new shortcut form
            Item {
                id: adder
                property bool open: false
                width: kc.width
                height: (addCard.height + 8) * addS.value
                clip: true
                visible: addS.value > 0.01
                Spring { id: addS; omega: 18; zeta: 0.9; target: adder.open ? 1 : 0 }
                Rectangle {
                    id: addCard
                    width: parent.width
                    height: addCol.implicitHeight + 28
                    radius: 14
                    color: SettingsUi.alpha(SettingsUi.accent, 0.08)
                    border.width: 1
                    border.color: SettingsUi.alpha(SettingsUi.accent, 0.35)
                    Column {
                        id: addCol
                        x: 16
                        y: 14
                        width: parent.width - 32
                        spacing: 10
                        Row {
                            spacing: 10
                            width: parent.width
                            FormField { id: nameF; width: (addCol.width - 10) * 0.35; placeholder: Lang.t("Name") }
                            FormField { id: cmdF; width: (addCol.width - 10) * 0.65; placeholder: Lang.t("Command"); mono: true }
                        }
                        Item {
                            width: parent.width
                            height: 38
                            KeyChip {
                                anchors.verticalCenter: parent.verticalCenter
                                keys: app.newKeys
                                placeholder: Lang.t("Set keys")
                                capturing: app.captureFor === "new"
                                onClicked: app.captureFor === "new" ? app.endCapture() : app.startCapture("new")
                            }
                            Btn {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                primary: true
                                opacity: cmdF.text.trim() && app.newKeys ? 1 : 0.45
                                text: Lang.t("Add")
                                onClicked: {
                                    if (!cmdF.text.trim() || !app.newKeys) return
                                    if (app.addBind(app.newKeys, cmdF.text.trim(), nameF.text.trim())) {
                                        nameF.text = ""; cmdF.text = ""; app.newKeys = ""; adder.open = false
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Repeater {
                model: app.bindGroups
                Column {
                    required property var modelData
                    required property int index
                    width: kc.width
                    // section titles: your config, then the ones made here
                    Item {
                        width: parent.width
                        readonly property bool head: index === 0 || modelData.custom !== app.bindGroups[index - 1].custom
                        height: head ? (index === 0 ? 30 : 46) : 0
                        visible: head
                        Text {
                            x: 10
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 8
                            text: modelData.custom ? Lang.t("ADDED HERE") : Lang.t("FROM YOUR CONFIG")
                            font.family: SettingsUi.font
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.letterSpacing: 1.2
                            color: SettingsUi.alpha(SettingsUi.accent, 0.9)
                        }
                    }
                    Repeater {
                        model: modelData.custom ? modelData.binds.map(b => ({ label: b.label, custom: true, binds: [b], where: "", code: b.command })) : [modelData]
                        BindRow {
                            required property var modelData
                            width: kc.width
                            group: modelData
                        }
                    }
                }
            }
        }
    }

    // one row of the Keybinds page: what it does + its key chips
    component BindRow: Item {
        id: br
        property var group: ({})
        height: Math.max(64, Math.max(brText.implicitHeight, chips.implicitHeight) + 24) + 4
        Rectangle {
            anchors.fill: parent
            anchors.bottomMargin: 4
            radius: 14
            color: SettingsUi.alpha(Qt.darker(SettingsUi.bgTint, 2.4), brHover.hovered ? 0.42 : 0.32)
            border.width: 1
            border.color: SettingsUi.alpha(SettingsUi.text, 0.06)
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        HoverHandler { id: brHover }
        Column {
            id: brText
            x: 18
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -2
            width: parent.width - chips.width - 50
            spacing: 2
            Text {
                textFormat: Text.PlainText
                width: parent.width
                text: Lang.said(br.group.label) || Lang.t("Shortcut")
                elide: Text.ElideRight
                font.family: SettingsUi.font
                font.pixelSize: 14
                color: SettingsUi.text
            }
            Text {
                textFormat: Text.PlainText
                width: parent.width
                visible: text !== ""
                text: br.group.code ?? ""
                elide: Text.ElideRight
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 11
                color: SettingsUi.textFaint
            }
        }
        Flow {
            id: chips
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -2
            width: Math.min(implicitW, br.width * 0.58)
            readonly property real implicitW: { let w = 0; for (let i = 0; i < chipRep.count; i++) w += (chipRep.itemAt(i)?.width ?? 0) + 6; return Math.max(0, w - 6) }
            spacing: 6
            Repeater {
                id: chipRep
                model: br.group.binds ?? []
                KeyChip {
                    required property var modelData
                    readonly property var b: modelData
                    keys: b.keys
                    moved: !!b.moved_from
                    disabled: !!b.disabled
                    custom: !!b.custom
                    fixed: !!b.mouse || /mouse/.test(b.keys)
                    capturing: app.captureFor === b
                    held: capturing ? app.heldMods : []
                    onClicked: {
                        if (disabled) app.enableBind(b)
                        else if (fixed) app.flash(Lang.t("Mouse shortcuts can't be moved"), false)
                        else if (capturing) app.endCapture()
                        else app.startCapture(b)
                    }
                    onRemoveClicked: app.disableBind(b)
                    onResetClicked: app.resetBind(b)
                }
            }
        }
    }

    // keycaps for one shortcut. Hover shows small badges on its top-right corner:
    // reset (moved ones) and turn off / delete. They float over the corner, so the
    // chip never changes size under the mouse, and hover is tracked with
    // HoverHandlers, which the badges' own MouseAreas can't steal.
    component KeyChip: Item {
        id: kch
        property string keys: ""
        property string placeholder: ""
        property bool moved: false
        property bool disabled: false
        property bool custom: false
        property bool fixed: false
        property bool capturing: false
        property var held: []
        signal clicked()
        signal removeClicked()
        signal resetClicked()
        readonly property bool hovering: chipHover.hovered || badgeHover.hovered
        readonly property bool editable: keys !== "" && placeholder === "" && !capturing
        width: kRow.implicitWidth + 16
        height: 34
        z: hovering ? 2 : 0

        Rectangle {
            anchors.fill: parent
            radius: 10
            color: kch.capturing ? SettingsUi.alpha(SettingsUi.accent, 0.18 + 0.1 * pulse.v)
                 : SettingsUi.alpha(SettingsUi.text, chipHover.hovered ? 0.1 : 0.05)
            border.width: 1
            border.color: kch.capturing ? SettingsUi.alpha(SettingsUi.accent, 0.7)
                        : kch.moved ? SettingsUi.alpha(SettingsUi.accent, 0.45) : SettingsUi.alpha(SettingsUi.text, 0.07)
            opacity: kch.disabled ? 0.45 : 1
            scale: km.pressed ? 0.95 : 1
            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        QtObject {
            id: pulse
            property real v: 0
            property SequentialAnimation anim: SequentialAnimation {
                running: kch.capturing
                loops: Animation.Infinite
                NumberAnimation { target: pulse; property: "v"; from: 0; to: 1; duration: 600; easing.type: Easing.InOutSine }
                NumberAnimation { target: pulse; property: "v"; from: 1; to: 0; duration: 600; easing.type: Easing.InOutSine }
            }
        }
        HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
        MouseArea {
            id: km
            anchors.fill: parent
            onClicked: kch.clicked()
        }
        Row {
            id: kRow
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            opacity: kch.disabled ? 0.45 : 1
            Repeater {
                model: kch.capturing ? kch.held.map(m => app.prettyKeys(m)[0]).concat([Lang.t("Press keys…")])
                     : kch.keys ? app.prettyKeys(kch.keys) : [kch.placeholder]
                Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool hint: kch.capturing && modelData === Lang.t("Press keys…") || !kch.keys && !kch.capturing
                    anchors.verticalCenter: parent.verticalCenter
                    width: kt.implicitWidth + (hint ? 4 : 14)
                    height: 24
                    radius: 6
                    color: hint ? "transparent" : SettingsUi.alpha(SettingsUi.text, 0.09)
                    border.width: hint ? 0 : 1
                    border.color: SettingsUi.alpha(SettingsUi.text, 0.1)
                    Rectangle {
                        visible: !parent.hint
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        anchors.margins: 1
                        height: 2
                        radius: 1
                        color: SettingsUi.alpha("#000000", 0.18)
                    }
                    Text {
                        id: kt
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: parent.hint ? 0 : -1
                        text: modelData
                        font.family: SettingsUi.font
                        font.pixelSize: 12
                        font.weight: parent.hint ? Font.Normal : Font.DemiBold
                        font.italic: parent.hint && kch.capturing
                        font.strikeout: kch.disabled
                        color: parent.hint ? (kch.capturing ? SettingsUi.accent : SettingsUi.textDim) : SettingsUi.text
                    }
                }
            }
        }

        // a moved shortcut keeps a small accent dot on its corner while not hovered
        Rectangle {
            visible: kch.moved && !kch.capturing && !badges.shown
            x: kch.width - 6
            y: -2
            width: 8; height: 8; radius: 4
            color: SettingsUi.accent
            layer.enabled: visible
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: SettingsUi.accent; shadowBlur: 0.6; shadowOpacity: 1; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        }
        Row {
            id: badges
            readonly property bool shown: kch.hovering && kch.editable && (kch.moved || !kch.disabled)
            x: kch.width - width + 8
            y: -9
            spacing: 3
            opacity: shown ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 120 } }
            HoverHandler { id: badgeHover }
            Badge {
                visible: kch.moved
                glyph: 0xF0450
                tip: Lang.t("Reset")
                onClicked: kch.resetClicked()
            }
            Badge {
                visible: !kch.disabled
                glyph: kch.custom ? 0xF0A7A : 0xF0156
                tip: kch.custom ? Lang.t("Delete") : Lang.t("Turn off")
                danger: true
                onClicked: kch.removeClicked()
            }
        }
    }
    component Badge: Rectangle {
        id: bd
        property int glyph: 0
        property string tip: ""
        property bool danger: false
        signal clicked()
        readonly property color tone: danger ? SettingsUi.danger : SettingsUi.accent
        width: 20
        height: 20
        radius: 10
        color: bm.containsMouse ? SettingsUi.alpha(tone, 0.9) : SettingsUi.alpha(Qt.darker(SettingsUi.bgTint, 3), 0.95)
        border.width: 1
        border.color: bm.containsMouse ? tone : SettingsUi.alpha(SettingsUi.text, 0.2)
        scale: bm.pressed ? 0.85 : bm.containsMouse ? 1.12 : 1
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
        Behavior on color { ColorAnimation { duration: 120 } }
        Text {
            anchors.centerIn: parent
            text: SettingsUi.glyph(bd.glyph)
            font.family: SettingsUi.iconFont
            font.pixelSize: 12
            color: bm.containsMouse ? Qt.darker(SettingsUi.bgTint, 3) : SettingsUi.textDim
        }
        MouseArea { id: bm; anchors.fill: parent; anchors.margins: -2; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bd.clicked() }
        // badges sit on the right edge: grow the tip leftwards so it isn't clipped
        ToolTipText { shown: bm.containsMouse && bd.tip !== ""; text: bd.tip; anchors.horizontalCenter: undefined; anchors.right: parent.right; anchors.rightMargin: -4 }
    }
    component FormField: Rectangle {
        id: ff
        property alias text: fi.text
        property string placeholder: ""
        property bool mono: false
        height: 38
        radius: 12
        color: SettingsUi.alpha(SettingsUi.text, fi.activeFocus ? 0.10 : 0.06)
        border.width: 1
        border.color: fi.activeFocus ? SettingsUi.alpha(SettingsUi.accent, 0.6) : SettingsUi.alpha(SettingsUi.text, 0.07)
        TextInput {
            id: fi
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            verticalAlignment: TextInput.AlignVCenter
            font.family: ff.mono ? "JetBrainsMono Nerd Font" : SettingsUi.font
            font.pixelSize: 13
            color: SettingsUi.text
            selectionColor: SettingsUi.alpha(SettingsUi.accent, 0.5)
            selectByMouse: true
            clip: true
            Keys.onEscapePressed: content.forceActiveFocus()
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: !fi.text
                text: ff.placeholder
                font.family: SettingsUi.font
                font.pixelSize: 13
                color: SettingsUi.textFaint
            }
        }
    }

    // ---- components -------------------------------------------------------------------
    // One rounded glass card per row; rows in a run look like one grouped list.
    component Card: Item {
        height: 68
        Rectangle {
            anchors.fill: parent
            anchors.bottomMargin: 4
            radius: 14
            color: SettingsUi.alpha(Qt.darker(SettingsUi.bgTint, 2.4), 0.32)
            border.width: 1
            border.color: SettingsUi.alpha(SettingsUi.text, 0.06)
        }
    }

    component RowText: Column {
        property string label
        property string desc
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text {
            width: parent.width
            text: parent.label
            elide: Text.ElideRight
            font.family: SettingsUi.font
            font.pixelSize: 14
            color: SettingsUi.text
        }
        Text {
            width: parent.width
            visible: text !== ""
            text: parent.desc
            elide: Text.ElideRight
            font.family: SettingsUi.font
            font.pixelSize: 12
            color: SettingsUi.textFaint
        }
    }

    component SettingRow: Item {
        id: sr
        property var data_: ({})
        property bool first: false
        readonly property string key: data_.key ?? ""
        readonly property var value: { app.values; ShellConfig.saved; return app.get(key) }
        readonly property bool known: value !== undefined
        readonly property bool on: !data_.needs || (app.values, ShellConfig.saved, app.get(data_.needs)) === true
        readonly property bool changed: { app.overrides; ShellConfig.saved; return app.isOverridden(key) }
        height: known ? (data_.desc ? 68 : 58) : 0
        visible: known
        opacity: on ? 1 : 0.4
        Behavior on opacity { NumberAnimation { duration: 180 } }

        Rectangle {
            anchors.fill: parent
            anchors.bottomMargin: 4
            radius: 14
            color: SettingsUi.alpha(Qt.darker(SettingsUi.bgTint, 2.4), rowHover.hovered ? 0.42 : 0.32)
            border.width: 1
            border.color: SettingsUi.alpha(SettingsUi.text, 0.06)
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        HoverHandler { id: rowHover }

        RowText {
            anchors.right: resetBtn.left
            anchors.verticalCenterOffset: -2
            label: sr.data_.label ?? ""
            desc: sr.data_.desc ?? ""
        }

        // dot + undo: this value comes from the Settings window
        Item {
            id: resetBtn
            anchors.right: control.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -2
            width: sr.changed ? 30 : 0
            height: 30
            visible: sr.changed
            Rectangle {
                anchors.fill: parent
                radius: 15
                color: SettingsUi.alpha(SettingsUi.text, rm.containsMouse ? 0.1 : 0)
            }
            Text {
                anchors.centerIn: parent
                text: rm.containsMouse ? SettingsUi.glyph(0xF0450) : ""
                font.family: SettingsUi.iconFont
                font.pixelSize: 16
                color: SettingsUi.textDim
            }
            Rectangle {
                anchors.centerIn: parent
                visible: !rm.containsMouse
                width: 7; height: 7; radius: 4
                color: SettingsUi.accent
                layer.enabled: visible
                layer.effect: MultiEffect { shadowEnabled: true; shadowColor: SettingsUi.accent; shadowBlur: 0.6; shadowOpacity: 1; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
            }
            MouseArea {
                id: rm
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: app.reset(sr.key)
            }
            ToolTipText { shown: rm.containsMouse; text: Lang.t("Reset") }
        }

        Loader {
            id: control
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -2
            enabled: sr.on
            sourceComponent: !sr.known ? null
                : sr.data_.type === "bool" ? boolC
                : sr.data_.type === "choice" ? choiceC
                : sr.data_.type === "text" ? textC
                : sliderC
        }
        Component {
            id: boolC
            Switch { on: sr.value === true; onToggled: app.set(sr.key, !(sr.value === true)) }
        }
        Component {
            id: choiceC
            Choice { options: sr.data_.monitorNames ? [["", Lang.t("Automatic")]].concat(Quickshell.screens.map(s => [s.name, s.name])) : sr.data_.options; value: sr.value; onPicked: (v) => app.set(sr.key, v) }
        }
        Component {
            id: textC
            TextBox { value: String(sr.value ?? ""); onCommitted: (t) => app.set(sr.key, t) }
        }
        Component {
            id: sliderC
            Slider_ {
                from: sr.data_.min ?? 0
                to: sr.data_.max ?? 100
                step: sr.data_.step ?? 1
                isFloat: sr.data_.type === "float"
                percent: !!sr.data_.percent
                unit: sr.data_.unit ?? ""
                value: Number(sr.value)
                onMoved: (v) => app.set(sr.key, v)
            }
        }
    }

    component ToolTipText: Rectangle {
        property bool shown: false
        property alias text: tt.text
        anchors.bottom: parent.top
        anchors.bottomMargin: 6
        anchors.horizontalCenter: parent.horizontalCenter
        width: tt.implicitWidth + 18
        height: 26
        radius: 8
        color: SettingsUi.alpha(Qt.darker(SettingsUi.bgTint, 3), 0.92)
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 140 } }
        Text {
            id: tt
            anchors.centerIn: parent
            font.family: SettingsUi.font
            font.pixelSize: 12
            color: SettingsUi.text
        }
    }

    component NavRow: Item {
        id: nr
        property var pageData: ({})
        readonly property bool selected: app.navPage === pageData.id
        readonly property int edits: { app.overrides; ShellConfig.saved; return pageData.items.filter(it => it.key && app.isOverridden(it.key)).length + (pageData.id === "input" ? app.keyEditCount : 0) }
        height: 40
        Rectangle {
            anchors.fill: parent
            radius: 12
            color: SettingsUi.hover
            opacity: nm.containsMouse && !nr.selected ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 120 } }
        }
        Text {
            id: ng
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            text: SettingsUi.glyph(nr.pageData.icon)
            font.family: SettingsUi.iconFont
            font.pixelSize: 18
            color: nr.selected ? SettingsUi.accent : SettingsUi.textDim
            Behavior on color { ColorAnimation { duration: 160 } }
        }
        Text {
            anchors.left: ng.right
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: nr.pageData.label
            font.family: SettingsUi.font
            font.pixelSize: 14
            font.weight: nr.selected ? Font.DemiBold : Font.Normal
            color: nr.selected ? SettingsUi.text : SettingsUi.textDim
        }
        // how many values on this page come from the Settings window
        Rectangle {
            visible: nr.edits > 0
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(20, cnt.implicitWidth + 10)
            height: 20
            radius: 10
            color: SettingsUi.alpha(SettingsUi.accent, 0.22)
            Text {
                id: cnt
                anchors.centerIn: parent
                text: nr.edits
                font.family: SettingsUi.font
                font.pixelSize: 11
                font.weight: Font.Bold
                color: SettingsUi.accent
            }
        }
        MouseArea {
            id: nm
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { content.forceActiveFocus(); app.page = nr.pageData.id }
        }
    }

    component Switch: Item {
        id: sw
        property bool on: false
        signal toggled()
        implicitWidth: 48
        implicitHeight: 28
        Spring { id: k; omega: 20; zeta: 0.7; target: sw.on ? 1 : 0 }
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 8
            height: parent.height + 4
            radius: height / 2
            color: SettingsUi.accent
            opacity: 0.5 * k.value
            visible: opacity > 0.01
            layer.enabled: visible
            layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 16 }
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: SettingsUi.mix(SettingsUi.alpha(SettingsUi.text, 0.12), SettingsUi.accent, SettingsUi.clamp01(k.value))
            border.width: 1
            border.color: SettingsUi.alpha(SettingsUi.text, 0.1 * (1 - SettingsUi.clamp01(k.value)))
        }
        Rectangle {
            x: 3 + (sw.width - 28) * k.value + (swm.pressed ? (sw.on ? -3 : 0) : 0)
            anchors.verticalCenter: parent.verticalCenter
            width: 22 + (swm.pressed ? 3 : 0)
            height: 22
            radius: 11
            color: sw.on ? Qt.lighter(SettingsUi.accent, 1.6) : SettingsUi.text
            Behavior on width { NumberAnimation { duration: 120 } }
        }
        MouseArea { id: swm; anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: sw.toggled() }
    }

    // track + glowing fill + knob; the number on the right is typed into too
    component Slider_: Item {
        id: sl
        property real from: 0
        property real to: 100
        property real step: 1
        property bool isFloat: false
        property bool percent: false
        property string unit: ""
        property real value: 0
        signal moved(real v)
        implicitWidth: 300
        implicitHeight: 32
        readonly property int decimals: step >= 1 ? 0 : Math.max(0, Math.ceil(-Math.log10(step) - 1e-9))
        readonly property real frac: SettingsUi.clamp01((value - from) / (to - from))
        Spring { id: fs; omega: 26; zeta: 1; target: sl.frac }
        function snapTo(v) {
            v = Math.max(from, Math.min(to, Math.round((v - from) / step) * step + from))
            return Number(v.toFixed(decimals))
        }
        function label(v) {
            if (percent) return Math.round(v * 100) + "%"
            return (decimals ? Number(v).toFixed(decimals) : String(Math.round(v))) + (unit === "%" ? unit : unit ? " " + unit : "")
        }

        Item {
            id: track
            width: parent.width - valueBox.width - 12
            height: parent.height
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 6
                radius: 3
                color: SettingsUi.alpha(SettingsUi.text, 0.12)
            }
            // glow under the fill
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(6, parent.width * fs.value)
                height: 8
                radius: 4
                color: SettingsUi.accent
                opacity: 0.55
                layer.enabled: true
                layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 12 }
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(6, parent.width * fs.value)
                height: 6
                radius: 3
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: SettingsUi.accentDeep }
                    GradientStop { position: 1; color: SettingsUi.accent }
                }
            }
            Rectangle {
                id: knob
                readonly property real size: drag.pressed ? 22 : drag.containsMouse ? 20 : 18
                x: (parent.width - 18) * fs.value - (size - 18) / 2
                anchors.verticalCenter: parent.verticalCenter
                width: size
                height: size
                radius: size / 2
                color: Qt.lighter(SettingsUi.accent, 1.55)
                border.width: 2
                border.color: SettingsUi.accent
                Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
            }
            MouseArea {
                id: drag
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                function at(mx) {
                    const v = sl.snapTo(sl.from + SettingsUi.clamp01((mx - 9) / (track.width - 18)) * (sl.to - sl.from))
                    if (v !== sl.value) sl.moved(v)
                }
                onPressed: (m) => at(m.x - 4)
                onPositionChanged: (m) => { if (pressed) at(m.x - 4) }
                onWheel: (w) => {
                    const v = sl.snapTo(sl.value + (w.angleDelta.y > 0 || w.angleDelta.x > 0 ? sl.step : -sl.step))
                    if (v !== sl.value) sl.moved(v)
                }
            }
        }
        Rectangle {
            id: valueBox
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 76
            height: 32
            radius: 10
            color: SettingsUi.alpha(SettingsUi.text, vi.activeFocus ? 0.10 : 0.06)
            border.width: 1
            border.color: vi.activeFocus ? SettingsUi.alpha(SettingsUi.accent, 0.6) : SettingsUi.alpha(SettingsUi.text, 0.07)
            TextInput {
                id: vi
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                horizontalAlignment: TextInput.AlignHCenter
                verticalAlignment: TextInput.AlignVCenter
                text: sl.label(sl.value)
                font.family: SettingsUi.font
                font.pixelSize: 13
                font.features: { "tnum": 1 }
                color: SettingsUi.text
                selectionColor: SettingsUi.alpha(SettingsUi.accent, 0.5)
                selectByMouse: true
                clip: true
                onActiveFocusChanged: if (activeFocus) selectAll()
                onEditingFinished: {
                    let n = parseFloat(text.replace(",", "."))
                    // left as it was: a value between the steps or beyond the slider stays too
                    if (!isNaN(n) && text !== sl.label(sl.value)) {
                        if (sl.percent) n = n / 100
                        const v = sl.snapTo(n)
                        if (v !== sl.value) sl.moved(v)
                    }
                    text = Qt.binding(() => sl.label(sl.value))
                    content.forceActiveFocus()
                }
                Keys.onEscapePressed: { text = Qt.binding(() => sl.label(sl.value)); content.forceActiveFocus() }
            }
        }
    }

    // segmented control with a sliding glowing pill
    component Choice: Item {
        id: ch
        property var options: []
        property var value
        signal picked(var v)
        readonly property int sel: options.findIndex(o => o[0] === value)
        implicitWidth: segs.implicitWidth + 8
        implicitHeight: 36
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: SettingsUi.alpha(SettingsUi.text, 0.06)
        }
        Spring { id: cx; omega: 18; zeta: 0.8; target: { segs.implicitWidth; return rep.itemAt(ch.sel)?.x ?? 0 } }
        Spring { id: cw; omega: 18; zeta: 0.8; target: { segs.implicitWidth; return rep.itemAt(ch.sel)?.width ?? 0 } }
        Component.onCompleted: Qt.callLater(() => { cx.snap(); cw.snap() })
        Item {
            visible: ch.sel >= 0
            x: 4 + cx.value
            y: 3
            width: cw.value
            height: ch.height - 6
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: SettingsUi.accent
                opacity: 0.5
                layer.enabled: true
                layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 14 }
            }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: SettingsUi.alpha(SettingsUi.accent, 0.3)
                border.width: 1
                border.color: SettingsUi.alpha(SettingsUi.accent, 0.65)
            }
        }
        Row {
            id: segs
            x: 4
            height: parent.height
            Repeater {
                id: rep
                model: ch.options
                Item {
                    required property var modelData
                    required property int index
                    width: segT.implicitWidth + 26
                    height: segs.height
                    Text {
                        id: segT
                        anchors.centerIn: parent
                        text: modelData[1]
                        font.family: SettingsUi.font
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: ch.sel === index ? SettingsUi.text : SettingsUi.textDim
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ch.picked(modelData[0]) }
                }
            }
        }
    }

    component TextBox: Rectangle {
        id: tb
        property string value
        signal committed(string text)
        implicitWidth: 220
        implicitHeight: 36
        radius: 12
        color: SettingsUi.alpha(SettingsUi.text, tf.activeFocus ? 0.10 : 0.06)
        border.width: 1
        border.color: tf.activeFocus ? SettingsUi.alpha(SettingsUi.accent, 0.6) : SettingsUi.alpha(SettingsUi.text, 0.07)
        Behavior on border.color { ColorAnimation { duration: 160 } }
        TextInput {
            id: tf
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            verticalAlignment: TextInput.AlignVCenter
            text: tb.value
            font.family: SettingsUi.font
            font.pixelSize: 13
            color: SettingsUi.text
            selectionColor: SettingsUi.alpha(SettingsUi.accent, 0.5)
            selectByMouse: true
            clip: true
            // applied on Enter / leaving the field, not per keystroke (a half-typed layout is invalid)
            onEditingFinished: {
                const t = text.trim()
                if (t !== tb.value) tb.committed(t)
                text = Qt.binding(() => tb.value)
            }
            Keys.onReturnPressed: content.forceActiveFocus()
            Keys.onEnterPressed: content.forceActiveFocus()
            Keys.onEscapePressed: { text = Qt.binding(() => tb.value); content.forceActiveFocus() }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: !tf.text && !tf.activeFocus
                text: Lang.lower(Lang.t("Default"))
                font: tf.font
                color: SettingsUi.textFaint
            }
        }
    }

    component Btn: Rectangle {
        id: b
        property string text
        property string glyph: ""
        property bool primary: false
        property bool danger: false
        signal clicked()
        width: br.implicitWidth + 34
        height: 36
        radius: 18
        color: primary ? SettingsUi.accent : danger ? SettingsUi.alpha(SettingsUi.danger, 0.2) : SettingsUi.alpha(SettingsUi.text, bm.containsMouse ? 0.1 : 0.06)
        border.width: danger ? 1 : 0
        border.color: SettingsUi.alpha(SettingsUi.danger, 0.6)
        scale: bm.pressed ? 0.94 : bm.containsMouse && primary ? 1.04 : 1
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
        Behavior on color { ColorAnimation { duration: 150 } }
        layer.enabled: primary
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: SettingsUi.accent; shadowBlur: 1; shadowOpacity: 0.6; shadowHorizontalOffset: 0; shadowVerticalOffset: 0 }
        Row {
            id: br
            anchors.centerIn: parent
            spacing: 6
            Text {
                visible: b.glyph !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: b.glyph
                font.family: SettingsUi.iconFont
                font.pixelSize: 15
                color: b.danger ? SettingsUi.danger : SettingsUi.textDim
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: b.text
                font.family: SettingsUi.font
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: b.primary ? SettingsUi.alpha(Qt.darker(SettingsUi.bgTint, 3), 0.95) : b.danger ? SettingsUi.danger : SettingsUi.text
            }
        }
        MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.clicked() }
    }
}
